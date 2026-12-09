import 'reflect-metadata';
import { plainToInstance } from 'class-transformer';
import { validateSync } from 'class-validator';
import { RecommendationQueryDto } from './dto/recommendation-query.dto';
import { ExistingProduct, parseCsv, planSeed, readProducts } from './product-csv';
import {
  Candidate,
  candidatesFor,
  cleanAiPicks,
  describeCandidate,
  dietPrompt,
  mergePicks,
  nutritionClaims,
  orderByDiet,
  pickByRule,
  prefers,
  ruleReason,
} from './recommend';

const HEAD = '﻿이름,종류,가격,판매처,상품URL,칼로리,탄수화물,단백질,지방\n';

describe('상품 CSV 읽기', () => {
  it('BOM·따옴표·CRLF를 처리한다', () => {
    expect(parseCsv('﻿a,"b,c","d ""e"""\r\n1,2,3\r\n\r\n')).toEqual([
      ['a', 'b,c', 'd "e"'],
      ['1', '2', '3'],
    ]);
  });

  it('영양 칸이 비면 null, 가격의 쉼표는 숫자로 읽는다', () => {
    const { products, warnings } = readProducts(
      HEAD + '"닭가슴살 1kg",식재료,"12,900",쿠팡,https://www.coupang.com/vp/products/1,,,,\n',
    );
    expect(warnings).toEqual([]);
    expect(products[0]).toMatchObject({ name: '닭가슴살 1kg', price: 12900, calories: null, protein: null });
  });

  it('https가 아닌 URL과 같은 파일 안 중복 URL은 경고하고 건너뛴다', () => {
    const { products, warnings, keepUrls } = readProducts(
      HEAD +
        'A,간식,1000,컬리,http://www.kurly.com/goods/1,,,,\n' +
        'B,간식,1000,컬리,javascript:alert(1),,,,\n' +
        'C,간식,1000,컬리,https://www.kurly.com/goods/2,,,,\n' +
        'D,간식,1000,컬리,https://www.kurly.com/goods/2,,,,\n' +
        'E,음료,1000,컬리,https://www.kurly.com/goods/3,,,,\n',
    );
    expect(products.map((p) => p.name)).toEqual(['C']);
    expect(warnings).toHaveLength(4);
    expect(warnings[0]).toContain('https로 시작하지 않는 URL');
    expect(keepUrls).toEqual(new Set(['https://www.kurly.com/goods/3'])); // 종류만 틀린 행
  });

  describe('이미지URL 칸 (없어도 됨)', () => {
    const IMG_HEAD = HEAD.replace('지방\n', '지방,이미지URL\n');
    const row = (n: number, image: string) => `P${n},간식,1000,컬리,https://www.kurly.com/goods/${n},,,,,${image}\n`;

    it('칸이 없으면 imageUrl을 정하지 않는다 (DB 값을 건드리지 않음)', () => {
      const { products, warnings } = readProducts(HEAD + 'A,간식,1000,컬리,https://www.kurly.com/goods/1,,,,\n');
      expect(warnings).toEqual([]);
      expect(products[0]).not.toHaveProperty('imageUrl');
    });

    it('빈 값은 null, assets/ 경로와 https 주소는 그대로 받는다', () => {
      const { products, warnings } = readProducts(
        IMG_HEAD + row(1, '') + row(2, 'assets/images/products/yogurt.svg') + row(3, 'https://cdn.example.com/a.png'),
      );
      expect(warnings).toEqual([]);
      expect(products.map((p) => p.imageUrl)).toEqual([
        null,
        'assets/images/products/yogurt.svg',
        'https://cdn.example.com/a.png',
      ]);
    });

    it('http, 상위 폴더(..), 다른 경로는 경고하고 비운다 (상품은 넣음)', () => {
      const { products, warnings } = readProducts(
        IMG_HEAD + row(1, 'http://cdn.example.com/a.png') + row(2, 'assets/../secret.png') + row(3, '/etc/a.png'),
      );
      expect(products.map((p) => p.imageUrl)).toEqual([null, null, null]);
      expect(warnings).toHaveLength(3);
      expect(warnings[0]).toContain('이미지URL');
    });
  });

  describe('영양기준 칸 (없어도 됨)', () => {
    const BASIS_HEAD = HEAD.replace('지방\n', '지방,이미지URL,영양기준\n');

    it('칸이 없으면 nutritionBasis를 정하지 않는다 (DB 값을 건드리지 않음)', () => {
      const { products } = readProducts(HEAD + 'A,간식,1000,컬리,https://www.kurly.com/goods/1,,,,\n');
      expect(products[0]).not.toHaveProperty('nutritionBasis');
    });

    it('값은 앞뒤 공백을 빼고 받고, 빈 값은 null', () => {
      const { products, warnings } = readProducts(
        BASIS_HEAD +
          'A,간식,1000,컬리,https://www.kurly.com/goods/1,85,12,5.4,1.8,, 1컵(90g)당 \n' +
          'B,간식,1000,컬리,https://www.kurly.com/goods/2,90,,,,,100g당\n' +
          'C,간식,1000,컬리,https://www.kurly.com/goods/3,,,,,,\n',
      );
      expect(warnings).toEqual([]);
      expect(products[0]).toMatchObject({ calories: 85, carbs: 12, protein: 5.4, fat: 1.8, nutritionBasis: '1컵(90g)당' });
      expect(products[1]).toMatchObject({ calories: 90, carbs: null, protein: null, fat: null, nutritionBasis: '100g당' });
      expect(products[2].nutritionBasis).toBeNull();
    });
  });

  it('필수 머리글이 없으면 멈춘다', () => {
    expect(() => readProducts('이름,가격\nA,1\n')).toThrow('종류');
  });
});

describe('seed 계획', () => {
  const base = { type: '간식', seller: '컬리', calories: null, carbs: null, protein: null, fat: null };
  const old = (id: number, url: string, extra: Partial<ExistingProduct> = {}): ExistingProduct => ({
    ...base, id, name: `상품${id}`, price: 1000, productUrl: url, isActive: true, imageUrl: null, ...extra,
  });

  it('이미지 칸이 있으면 imageUrl만 바뀌어도 갱신하고, 칸이 없으면(undefined) 비교하지 않는다', () => {
    const existing = [old(1, 'u1', { imageUrl: 'assets/a.svg' }), old(2, 'u2'), old(3, 'u3', { imageUrl: 'assets/c.svg' })];
    const csv = [
      { ...base, name: '상품1', price: 1000, productUrl: 'u1', imageUrl: null }, // 이미지 지움 → 갱신
      { ...base, name: '상품2', price: 1000, productUrl: 'u2', imageUrl: null }, // 그대로
      { ...base, name: '상품3', price: 1000, productUrl: 'u3' }, // 칸 없음 → 그대로
    ];
    const plan = planSeed(existing, csv);
    expect(plan.toUpdate.map((p) => p.id)).toEqual([1]);
    expect(plan.unchanged).toBe(2);
  });

  it('영양기준 칸이 있으면 기준만 바뀌어도 갱신하고, 칸이 없으면(undefined) 비교하지 않는다', () => {
    const existing = [old(1, 'u1'), old(2, 'u2', { nutritionBasis: '100g당' }), old(3, 'u3', { nutritionBasis: '100g당' })];
    const csv = [
      { ...base, name: '상품1', price: 1000, productUrl: 'u1', nutritionBasis: '100g당' }, // 새로 생김 → 갱신
      { ...base, name: '상품2', price: 1000, productUrl: 'u2', nutritionBasis: '100g당' }, // 그대로
      { ...base, name: '상품3', price: 1000, productUrl: 'u3' }, // 칸 없음 → 그대로
    ];
    const plan = planSeed(existing, csv);
    expect(plan.toUpdate.map((p) => p.id)).toEqual([1]);
    expect(plan.unchanged).toBe(2);
  });

  it('추가·갱신·변경 없음·비활성을 나눈다', () => {
    const existing = [old(1, 'u1'), old(2, 'u2'), old(3, 'u3'), old(4, 'u4', { isActive: false })];
    const csv = [
      { ...base, name: '상품1', price: 1000, productUrl: 'u1' }, // 그대로
      { ...base, name: '상품2', price: 1500, productUrl: 'u2' }, // 가격 바뀜
      { ...base, name: '상품4', price: 1000, productUrl: 'u4' }, // 비활성 → 다시 활성
      { ...base, name: '새 상품', price: 900, productUrl: 'u5' },
    ];
    const plan = planSeed(existing, csv);
    expect(plan.unchanged).toBe(1);
    expect(plan.toUpdate.map((p) => p.id)).toEqual([2, 4]);
    expect(plan.toInsert.map((p) => p.productUrl)).toEqual(['u5']);
    expect(plan.toDeactivate).toEqual([3]); // CSV에서 빠진 활성 상품만
  });

  it('행이 잘못돼 건너뛴 상품은 비활성화하지 않는다', () => {
    expect(planSeed([old(1, 'u1')], [], new Set(['u1'])).toDeactivate).toEqual([]);
  });
});

describe('쇼핑 추천', () => {
  const c = (id: number, name: string, type: string, extra: Partial<Candidate> = {}): Candidate => ({
    id, name, type, calories: null, carbs: null, protein: null, fat: null, ...extra,
  });
  const list = [
    c(1, '저염 닭가슴살 100g', '식재료'),
    c(2, '차돌 숙주볶음 밀키트', '밀키트'),
    c(3, '찹스테이크 밀키트', '밀키트'),
    c(4, '그릭요거트 플레인', '간식'),
    c(5, '곱창 볶음 밀키트', '밀키트'),
    c(6, '어묵탕 밀키트', '밀키트'),
  ];
  const zero = { calories: 0, carbs: 0, protein: 0, fat: 0 };

  const byId = new Map(list.map((p) => [p.id, p]));
  const fallback = (p: Candidate) => `기본 ${p.id}`;

  it('목록에 없는 id, 중복, 가격·주소가 든 이유는 버린다', () => {
    const { picks } = cleanAiPicks(
      [
        { productId: 1, reason: '오늘 저녁으로 곁들이기 좋아요' },
        { productId: 99, reason: '없는 상품' },
        { productId: 1, reason: '중복' },
        { productId: 2, reason: '지금 6,480원으로 저렴해요' },
        { productId: 3, reason: 'https://evil.example 에서 사세요' },
        { productId: '4', reason: '문자 id' },
        { productId: 5, reason: '  한 끼로   든든해요  ' },
      ],
      byId,
      fallback,
    );
    expect(picks).toEqual([
      { id: 1, reason: '오늘 저녁으로 곁들이기 좋아요' },
      { id: 5, reason: '한 끼로 든든해요' },
    ]);
    expect(cleanAiPicks({ productId: 1 }, byId, fallback).picks).toEqual([]);
  });

  it('영양 정보가 없는 상품의 영양 특징 표현은 기본 문장으로 바꾼다', () => {
    const { picks, replaced } = cleanAiPicks(
      [
        { productId: 1, reason: '고단백 저지방 식단에 필수적인 닭가슴살입니다.' },
        { productId: 4, reason: '설탕이 없어 칼로리 부담 없이 먹을 수 있어요' },
        { productId: 2, reason: '단백질과 채소로 균형 잡힌 식사가 돼요' },
        { productId: 3, reason: '오늘 단백질이 60g 부족해 한 끼로 골랐어요' }, // 사용자 기준이라 그대로
      ],
      byId,
      fallback,
    );
    expect(replaced).toBe(3);
    expect(picks.map((p) => p.reason)).toEqual(['기본 1', '기본 4', '기본 2', '오늘 단백질이 60g 부족해 한 끼로 골랐어요']);
  });

  it('영양 값이 등록된 상품은 그 영양소 표현만 허용한다', () => {
    const known = c(9, '닭가슴살', '식재료', { calories: 110, protein: 23 });
    expect(nutritionClaims('단백질이 풍부하고 칼로리가 낮아요', known)).toEqual([]);
    expect(nutritionClaims('저지방이라 좋아요', known)).toEqual(['저지방']); // 지방 값은 없음
    expect(nutritionClaims('건강한 간식이에요', known)).toEqual([]); // 영양 값이 하나라도 있음
    expect(nutritionClaims('건강한 간식이에요', list[3])).toEqual(['건강한']);
  });

  describe('추정 영양값 (영양기준에 "추정")', () => {
    const kit = c(4, '차돌박이 숙주볶음 밀키트', '밀키트', {
      calories: 498, carbs: 26, protein: 42, fat: 25, nutritionBasis: '1인분(300g) 추정',
    });

    it('영양 특징 표현은 값이 있어도 허용하지 않는다', () => {
      expect(nutritionClaims('고단백 밀키트예요', kit)).toEqual(['고단백']);
      expect(nutritionClaims('저지방이라 가벼워요', kit)).toEqual(['저지방']);
      expect(nutritionClaims('건강한 한 끼예요', kit)).toEqual(['건강한']);
      expect(nutritionClaims('오늘 저녁 한 끼로 좋아요', kit)).toEqual([]);
    });

    it('수치를 말하면 "추정"을 함께 써야 한다', () => {
      expect(nutritionClaims('498kcal라 남은 칼로리 안에 들어와요', kit)).toEqual(['498kcal']);
      expect(nutritionClaims('1인분 추정 498kcal라 남은 칼로리 안에 들어와요', kit)).toEqual([]);
      // 추정이 아닌 상품은 그대로
      expect(nutritionClaims('115kcal라 좋아요', c(1, '닭가슴살', '식재료', { calories: 115 }))).toEqual([]);
    });

    it('규칙 이유: 칼로리 비교는 "추정"을 붙이고, 추정 단백질 값으로는 단백질 문장을 만들지 않는다', () => {
      expect(ruleReason(kit, zero, { calories: 2000, protein: 100 })).toBe(
        '1인분(300g) 추정 498kcal라 오늘 남은 2,000kcal 안에 들어와요',
      );
      // 같은 값이 추정이 아니면 단백질 문장이 나온다(42g×4 / 498kcal ≥ 30%)
      expect(ruleReason({ ...kit, nutritionBasis: '1팩당' }, zero, { calories: 2000, protein: 100 })).toBe(
        '오늘 단백질이 100g 부족해 단백질 42g이 들어 있는 상품이에요',
      );
    });

    it('Gemini가 추정 상품에 영양 특징을 쓰면 규칙 이유(추정 포함)로 바꾼다', () => {
      const { picks } = cleanAiPicks(
        [{ productId: 4, reason: '고단백 밀키트라 좋아요' }],
        new Map([[4, kit]]),
        (p) => ruleReason(p, zero, { calories: 2000 }),
      );
      expect(picks[0].reason).toBe('1인분(300g) 추정 498kcal라 오늘 남은 2,000kcal 안에 들어와요');
    });
  });

  it('AI 결과가 4개보다 적으면 규칙 결과로 채우고, 6개를 넘지 않는다', () => {
    const rule = [1, 2, 3, 4, 5].map((id) => ({ id, reason: 'r' }));
    expect(mergePicks([{ id: 4, reason: 'ai' }], rule).map((p) => p.id)).toEqual([4, 1, 2, 3]);
    const many = [1, 2, 3, 4, 5, 6, 7].map((id) => ({ id, reason: 'ai' }));
    expect(mergePicks(many, rule)).toHaveLength(6);
  });

  describe('refresh 후보 (최근 2번 추천 제외)', () => {
    const ids = (history?: number[][]) => candidatesFor(list, history).map((p) => p.id);

    it('기록이 없으면 전부 후보', () => {
      expect(ids(undefined)).toEqual([1, 2, 3, 4, 5, 6]);
      expect(ids([])).toEqual([1, 2, 3, 4, 5, 6]);
    });

    it('최근 2번에 나온 상품을 모두 뺀다', () => {
      expect(ids([[1], [2]])).toEqual([3, 4, 5, 6]);
    });

    it('2번보다 오래된 추천은 빼지 않는다', () => {
      expect(ids([[6], [1], [2]])).toEqual([3, 4, 5, 6]);
    });

    it('4개가 안 되면 가장 오래전에 추천한 상품부터 다시 쓴다', () => {
      expect(ids([[1, 2], [3]])).toEqual([1, 4, 5, 6]); // 1이 가장 오래됨
      expect(ids([[1, 2, 3], [4, 5, 6]])).toEqual([1, 2, 3, 4]); // 모두 빠지면 오래된 순서로 4개 복귀
    });

    it('두 번 다 나온 상품은 최근 추천으로 본다', () => {
      // 2는 두 번째에도 나와서 1보다 최근 → 1이 먼저 복귀
      expect(ids([[2, 1], [2, 3]])).toEqual([1, 4, 5, 6]);
    });

    it('지금 없는(비활성) 상품 id는 개수에 넣지 않는다', () => {
      expect(ids([[98, 99], [1, 2]])).toEqual([3, 4, 5, 6]);
    });
  });

  it('영양 정보가 없으면 남은 칼로리가 많을 때 밀키트, 단백질이 부족하면 단백질 식품을 앞에 둔다', () => {
    const picks = pickByRule(list, zero, { calories: 2000, protein: 60 });
    expect(picks).toHaveLength(5);
    // 영양 정보가 없으니 "단백질 식품"이라 단정하지 않고 이름만 근거로 말한다
    expect(picks[0]).toEqual({ id: 1, reason: "오늘 단백질이 60g 부족해 이름에 '닭가슴살'이 들어간 상품을 골랐어요" });
    expect(ruleReason(list[3], zero, { calories: 2000 })).toBe("이름에 '그릭'이 들어간 상품을 골랐어요");
    for (const p of picks) expect(nutritionClaims(p.reason, byId.get(p.id)!)).toEqual([]);
    expect(picks.find((p) => p.id === 2)?.reason).toBe('오늘 2,000kcal가 남아 한 끼로 챙기기 좋은 밀키트예요');
    // 한 종류가 몰리지 않게 처음엔 종류마다 2개까지
    expect(picks.slice(0, 3).map((p) => p.id).sort()).toEqual([1, 2, 3]);
  });

  it('남은 칼로리가 적으면 간식을 앞에 둔다', () => {
    const picks = pickByRule(list, { ...zero, calories: 1800 }, { calories: 2000 });
    expect(picks[0].id).toBe(4);
  });

  it('Gemini에는 가격·주소 없이 id·이름·종류·영양만 보낸다', () => {
    expect(describeCandidate(c(7, '두부', '식재료', { calories: 80, protein: 8 }))).toBe(
      '7 | 두부 | 식재료 | 80kcal · 단 8g',
    );
    expect(describeCandidate(list[1])).toBe('2 | 차돌 숙주볶음 밀키트 | 밀키트 | 영양 정보 없음');
  });

  it('영양기준이 있으면 Gemini 상품 줄과 규칙 이유에 기준량을 붙인다', () => {
    const yogurt = c(9, '그릭요거트', '간식', { calories: 85, carbs: 12, protein: 5.4, fat: 1.8, nutritionBasis: '1컵(90g)당' });
    expect(describeCandidate(yogurt)).toBe('9 | 그릭요거트 | 간식 | 85kcal · 탄 12g · 단 5.4g · 지 1.8g (1컵(90g)당)');
    expect(ruleReason(yogurt, zero, { calories: 2000 })).toBe('1컵(90g)당 85kcal라 오늘 남은 2,000kcal 안에 들어와요');
    // 기준이 없으면 예전 문장 그대로
    expect(ruleReason({ ...yogurt, nutritionBasis: null }, zero, { calories: 2000 })).toBe(
      '85kcal라 오늘 남은 2,000kcal 안에 들어와요',
    );
  });
});

describe('선호 식단 (완제품·밀키트·혼합)', () => {
  const c = (id: number, name: string, type: string): Candidate => ({
    id, name, type, calories: null, carbs: null, protein: null, fat: null,
  });
  const list = [
    c(1, '저염 닭가슴살 100g', '식재료'),
    c(2, '차돌 숙주볶음 밀키트', '밀키트'),
    c(3, '찹스테이크 밀키트', '밀키트'),
    c(4, '그릭요거트 플레인', '간식'),
    c(5, '곱창 볶음 밀키트', '밀키트'),
    c(6, '어묵탕 밀키트', '밀키트'),
    c(7, '현미 누룽지', '간식'),
  ];
  const typeOf = (id: number) => list.find((p) => p.id === id)?.type;
  const zero = { calories: 0, carbs: 0, protein: 0, fat: 0 };
  const goal = { calories: 2000, protein: 60 };

  it('완제품은 식재료·간식, 밀키트는 밀키트를 앞에 둔다', () => {
    expect(['식재료', '간식', '밀키트'].map((t) => prefers('ready', t))).toEqual([true, true, false]);
    expect(['식재료', '간식', '밀키트'].map((t) => prefers('mealkit', t))).toEqual([false, false, true]);
    expect(prefers('mixed', '밀키트')).toBe(false);
  });

  it('혼합(mixed)이면 규칙 추천이 예전과 같다', () => {
    expect(pickByRule(list, zero, goal, undefined, 'mixed')).toEqual(pickByRule(list, zero, goal));
  });

  it('밀키트 위주면 규칙 추천에 밀키트가 3개까지 들어간다', () => {
    const types = (picks: { id: number }[]) => picks.map((p) => typeOf(p.id));
    expect(types(pickByRule(list, zero, goal)).filter((t) => t === '밀키트')).toHaveLength(2);
    const mealkit = pickByRule(list, zero, goal, undefined, 'mealkit');
    expect(types(mealkit).filter((t) => t === '밀키트')).toHaveLength(3);
  });

  it('완제품 위주면 간식이 밀키트보다 앞으로 오고, 최종 순서는 orderByDiet가 보장한다', () => {
    const noProtein = { calories: 2000 };
    // 혼합: 칼로리가 많이 남아 밀키트 2개가 간식보다 앞에 온다
    expect(pickByRule(list, zero, noProtein).map((p) => p.id)).toEqual([1, 2, 3, 4, 7]);
    // 완제품: 가산점으로 간식(4)이 밀키트보다 앞으로 온다
    const picks = pickByRule(list, zero, noProtein, undefined, 'ready');
    expect(picks.map((p) => p.id)).toEqual([1, 4, 2, 3, 7]);
    // 서버는 합친 뒤 orderByDiet로 선호 종류를 반드시 앞에 둔다
    expect(orderByDiet(picks, typeOf, 'ready').map((p) => p.id)).toEqual([1, 4, 7, 2, 3]);
  });

  it('orderByDiet는 선호 종류를 앞으로 옮기고 무리 안의 순서는 지킨다', () => {
    const picks = [5, 1, 2, 4, 3].map((id) => ({ id, reason: `이유 ${id}` }));
    expect(orderByDiet(picks, typeOf, 'ready').map((p) => p.id)).toEqual([1, 4, 5, 2, 3]);
    expect(orderByDiet(picks, typeOf, 'mealkit').map((p) => p.id)).toEqual([5, 2, 3, 1, 4]);
    expect(orderByDiet(picks, typeOf, 'mixed')).toEqual(picks);
  });

  it('Gemini 프롬프트 줄: 혼합이면 없고, 완제품·밀키트면 종류를 말한다', () => {
    expect(dietPrompt('mixed')).toBeNull();
    expect(dietPrompt('ready')).toContain('식재료·간식');
    expect(dietPrompt('mealkit')).toContain('밀키트');
  });

  it('쿼리 diet는 ready·mealkit·mixed만 받고, 없으면 그대로 둔다', () => {
    const errors = (q: Record<string, string>) =>
      validateSync(plainToInstance(RecommendationQueryDto, { calories: '2000', ...q })).map((e) => e.property);
    expect(errors({})).toEqual([]);
    for (const diet of ['ready', 'mealkit', 'mixed']) expect(errors({ diet })).toEqual([]);
    expect(errors({ diet: 'vegan' })).toEqual(['diet']);
  });
});

describe('추천 쿼리 (목표는 앱이 보낸 값만)', () => {
  const errors = (q: Record<string, string>) =>
    validateSync(plainToInstance(RecommendationQueryDto, q)).map((e) => e.property);

  it('calories가 없으면 거절한다 (서버 dailyCalorieGoal로 대신하지 않음)', () => {
    expect(errors({ refresh: 'false' })).toContain('calories');
  });

  it('앱이 보낸 목표는 숫자로 바꿔 그대로 받는다', () => {
    const q = plainToInstance(RecommendationQueryDto, {
      refresh: 'true', calories: '1850', carbs: '194', protein: '97', fat: '48',
    });
    expect(validateSync(q)).toEqual([]);
    expect(q).toMatchObject({ refresh: true, calories: 1850, carbs: 194, protein: 97, fat: 48 });
  });
});
