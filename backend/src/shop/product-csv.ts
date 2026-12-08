// data/products.csv를 읽어 product 테이블과 맞추는 계산. DB를 건드리지 않는 순수 함수라 테스트하기 쉽다.

export const PRODUCT_TYPES = ['식재료', '밀키트', '간식'] as const;

export type ProductInput = {
  name: string;
  type: string;
  price: number;
  seller: string;
  productUrl: string;
  calories: number | null;
  carbs: number | null;
  protein: number | null;
  fat: number | null;
  // 앱에 넣은 이미지(assets/…) 또는 https 이미지 주소. 비면 null.
  // undefined는 CSV에 이미지URL 칸이 없다는 뜻이라 DB 값을 건드리지 않는다.
  imageUrl?: string | null;
  // 영양 값의 기준량(예: '100g당'). 비면 null, undefined는 CSV에 영양기준 칸이 없다는 뜻(DB 값 유지).
  nutritionBasis?: string | null;
};

// DB에 이미 있는 상품 중 비교에 필요한 칸
export type ExistingProduct = Omit<ProductInput, 'imageUrl' | 'nutritionBasis'> & {
  id: number;
  isActive: boolean;
  imageUrl: string | null;
  nutritionBasis?: string | null;
};

const HEADERS = {
  name: '이름',
  type: '종류',
  price: '가격',
  seller: '판매처',
  productUrl: '상품URL',
  calories: '칼로리',
  carbs: '탄수화물',
  protein: '단백질',
  fat: '지방',
} as const;

// 없어도 되는 머리글
const IMAGE_HEADER = '이미지URL';
const BASIS_HEADER = '영양기준';

/** CSV 글을 행·칸으로 나눈다. BOM, 따옴표("a,b"), 따옴표 안의 "" , CRLF를 처리한다. */
export function parseCsv(text: string): string[][] {
  const src = text.replace(/^﻿/, '');
  const rows: string[][] = [];
  let row: string[] = [];
  let cell = '';
  let quoted = false;
  for (let i = 0; i < src.length; i++) {
    const c = src[i];
    if (quoted) {
      if (c === '"' && src[i + 1] === '"') {
        cell += '"';
        i++;
      } else if (c === '"') {
        quoted = false;
      } else {
        cell += c;
      }
    } else if (c === '"') {
      quoted = true;
    } else if (c === ',') {
      row.push(cell);
      cell = '';
    } else if (c === '\n' || c === '\r') {
      if (c === '\r' && src[i + 1] === '\n') i++;
      row.push(cell);
      rows.push(row);
      row = [];
      cell = '';
    } else {
      cell += c;
    }
  }
  if (cell !== '' || row.length) {
    row.push(cell);
    rows.push(row);
  }
  // 완전히 빈 줄은 버린다
  return rows.filter((r) => r.some((v) => v.trim() !== ''));
}

function optionalNumber(raw: string, label: string, line: number, warnings: string[]): number | null {
  const v = raw.trim();
  if (v === '') return null;
  const n = Number(v.replace(/,/g, ''));
  if (!Number.isFinite(n) || n < 0) {
    warnings.push(`${line}행: ${label} "${v}"는 숫자가 아니라 비워 둡니다`);
    return null;
  }
  return n;
}

/** 이미지 칸: 빈 값은 null, assets/… 경로나 https 주소만 받고 나머지는 경고하고 비운다. */
export function readImageUrl(raw: string, line: number, warnings: string[]): string | null {
  const v = raw.trim();
  if (v === '') return null;
  if (/^assets\/[^\s]+$/.test(v) && !v.split('/').includes('..')) return v;
  try {
    if (v.startsWith('https://') && new URL(v).protocol === 'https:') return v;
  } catch {
    // 아래에서 경고
  }
  warnings.push(`${line}행: 이미지URL "${v}"은 assets/ 경로나 https 주소가 아니라 비워 둡니다`);
  return null;
}

/**
 * CSV 글을 상품 목록으로 바꾼다. 잘못된 행은 경고를 남기고 건너뛴다.
 * keepUrls: https 주소는 맞지만 다른 칸이 잘못돼 건너뛴 행의 주소. 이 상품은 비활성화하지 않는다.
 */
export function readProducts(text: string): {
  products: ProductInput[];
  warnings: string[];
  keepUrls: Set<string>;
} {
  const [header, ...body] = parseCsv(text);
  if (!header) throw new Error('CSV가 비어 있어요.');
  const names = header.map((h) => h.trim());
  const col = {} as Record<keyof typeof HEADERS, number>;
  for (const [key, label] of Object.entries(HEADERS)) {
    const index = names.indexOf(label);
    if (index < 0) throw new Error(`CSV 머리글에 "${label}" 칸이 없어요.`);
    col[key as keyof typeof HEADERS] = index;
  }
  const imageCol = names.indexOf(IMAGE_HEADER); // -1이면 칸 없음
  const basisCol = names.indexOf(BASIS_HEADER); // -1이면 칸 없음

  const products: ProductInput[] = [];
  const warnings: string[] = [];
  const keepUrls = new Set<string>();
  const seen = new Set<string>();
  body.forEach((cells, i) => {
    const line = i + 2; // 머리글이 1행
    const get = (key: keyof typeof HEADERS) => (cells[col[key]] ?? '').trim();

    const productUrl = get('productUrl');
    let url: URL | null = null;
    try {
      url = new URL(productUrl);
    } catch {
      // 아래에서 경고
    }
    if (!productUrl.startsWith('https://') || url?.protocol !== 'https:') {
      warnings.push(`${line}행: https로 시작하지 않는 URL이라 건너뜁니다 (${productUrl || '빈 값'})`);
      return;
    }
    if (seen.has(productUrl)) {
      warnings.push(`${line}행: 같은 URL이 앞에 있어 건너뜁니다 (${productUrl})`);
      return;
    }
    seen.add(productUrl);

    const name = get('name');
    const type = get('type');
    const seller = get('seller');
    const priceText = get('price').replace(/[,\s원]/g, '');
    const problem = !name
      ? '이름이 비어 있어'
      : !(PRODUCT_TYPES as readonly string[]).includes(type)
        ? `종류 "${type}"가 식재료/밀키트/간식이 아니어서`
        : !/^\d+$/.test(priceText)
          ? `가격 "${get('price')}"가 숫자가 아니어서`
          : !seller
            ? '판매처가 비어 있어'
            : null;
    if (problem) {
      warnings.push(`${line}행: ${problem} 건너뜁니다 (기존 상품이면 그대로 둡니다)`);
      keepUrls.add(productUrl);
      return;
    }

    products.push({
      name,
      type,
      price: Number(priceText),
      seller,
      productUrl,
      calories: optionalNumber(get('calories'), '칼로리', line, warnings),
      carbs: optionalNumber(get('carbs'), '탄수화물', line, warnings),
      protein: optionalNumber(get('protein'), '단백질', line, warnings),
      fat: optionalNumber(get('fat'), '지방', line, warnings),
      ...(imageCol >= 0 && { imageUrl: readImageUrl(cells[imageCol] ?? '', line, warnings) }),
      ...(basisCol >= 0 && { nutritionBasis: (cells[basisCol] ?? '').trim() || null }),
    });
  });
  return { products, warnings, keepUrls };
}

const FIELDS = ['name', 'type', 'price', 'seller', 'calories', 'carbs', 'protein', 'fat'] as const;

// CSV에 이미지·영양기준 칸이 있을 때만(undefined가 아닐 때만) 비교한다
const changed = (old: ExistingProduct, p: ProductInput) =>
  FIELDS.some((f) => old[f] !== p[f]) ||
  (p.imageUrl !== undefined && (old.imageUrl ?? null) !== p.imageUrl) ||
  (p.nutritionBasis !== undefined && (old.nutritionBasis ?? null) !== p.nutritionBasis);

/**
 * CSV 상품과 DB 상품을 비교해 할 일을 정한다.
 * - 새 URL → 추가
 * - 있는 URL → CSV 값으로 갱신(값이 같고 이미 활성이면 변경 없음). 비활성이었으면 다시 활성
 * - CSV에서 빠진 활성 상품 → 비활성 (keepUrls에 있으면 그대로)
 */
export function planSeed(
  existing: ExistingProduct[],
  products: ProductInput[],
  keepUrls: Set<string> = new Set(),
) {
  const byUrl = new Map(existing.map((p) => [p.productUrl, p]));
  const inCsv = new Set(products.map((p) => p.productUrl));
  const toInsert: ProductInput[] = [];
  const toUpdate: (ProductInput & { id: number })[] = [];
  let unchanged = 0;
  for (const p of products) {
    const old = byUrl.get(p.productUrl);
    if (!old) {
      toInsert.push(p);
    } else if (!old.isActive || changed(old, p)) {
      toUpdate.push({ ...p, id: old.id });
    } else {
      unchanged++;
    }
  }
  const toDeactivate = existing
    .filter((p) => p.isActive && !inCsv.has(p.productUrl) && !keepUrls.has(p.productUrl))
    .map((p) => p.id);
  return { toInsert, toUpdate, toDeactivate, unchanged };
}
