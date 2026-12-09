// 쇼핑 추천의 계산 부분. Gemini 응답은 믿지 않고 여기서 검사하며, Gemini를 못 쓰면 규칙으로 고른다.
import { Nutrients } from '../ai/tip';

export type Candidate = {
  id: number;
  name: string;
  type: string;
  calories: number | null;
  carbs: number | null;
  protein: number | null;
  fat: number | null;
  // 영양 값의 기준량(예: '100g당'). 없으면 null/undefined
  nutritionBasis?: string | null;
};

/** 하루 목표. 칼로리만 있을 수도 있다(앱이 탄·단·지 목표를 안 보낸 경우). */
export type Goal = { calories: number; carbs?: number; protein?: number; fat?: number };

export type Pick = { id: number; reason: string };

/** 선호 식단(앱 프로필 "AI 추천 설정"). mixed는 지금처럼 고른다. */
export type Diet = 'ready' | 'mealkit' | 'mixed';
export const DIETS: Diet[] = ['ready', 'mealkit', 'mixed'];

/** 선호 식단이 앞에 두는 상품 종류. 완제품 = 바로 먹는 식재료·간식. */
const DIET_TYPES: Record<Diet, string[]> = {
  ready: ['식재료', '간식'],
  mealkit: ['밀키트'],
  mixed: [],
};

/** 이 종류를 선호 식단이 앞에 두는지. */
export function prefers(diet: Diet, type: string): boolean {
  return DIET_TYPES[diet].includes(type);
}

/** Gemini 프롬프트에 넣는 선호 한 줄. mixed면 null(프롬프트를 바꾸지 않는다). */
export function dietPrompt(diet: Diet): string | null {
  const types = DIET_TYPES[diet];
  if (!types.length) return null;
  const label = diet === 'ready' ? '완제품(바로 먹는 식재료·간식)' : '밀키트';
  return `사용자는 ${label}을 선호해. 오늘 목표에 맞는 상품 중에서 종류가 ${types.join('·')}인 상품을 먼저 골라.`;
}

// 선호 종류 상품의 규칙 점수 가산(단백질 판단과 같은 크기라 영양 판단을 뒤집지 않는다)
const DIET_BONUS = 2;

export const MIN_PICKS = 4;
export const MAX_PICKS = 6;
const RULE_PICKS = 5;
const REASON_MAX = 60;

// 이름에 이런 단어가 있으면 단백질이 부족한 날 앞에 둔다(영양 정보가 없는 상품용).
// 이유 문장에는 "이름에 '닭가슴살'이 들어간"처럼 등록된 이름만 근거로 쓴다.
const PROTEIN_WORDS = /닭가슴살|그릭|단백|프로틴|두부|계란|달걀|연어/;
const LIGHT_WORDS = /저염|무가당|설탕무첨가|달지않은|무첨가|플레인/;

// 상품의 영양 특징을 말하는 표현. 해당 영양 값이 등록된 상품에만 쓸 수 있다.
// 사용자 쪽 이야기("오늘 단백질이 60g 부족해")는 걸리지 않게 상품 특징을 말하는 꼴만 잡는다.
type ClaimField = 'protein' | 'fat' | 'calories' | 'carbs' | 'any';
const CLAIMS: { field: ClaimField; re: RegExp }[] = [
  { field: 'protein', re: /고단백|단백질\s*(이|가)?\s*(풍부|많|높|가득|함량|듬뿍)|단백질\s*(을|를)?\s*(보충|섭취|공급|충전|챙기)|단백질\s*공급원|단백질원/ },
  { field: 'fat', re: /저지방|무지방|지방\s*(이|가)?\s*(적|낮|없)/ },
  { field: 'calories', re: /저칼로리|칼로리\s*(가|이)?\s*(낮|적)|칼로리\s*부담|칼로리\s*걱정/ },
  { field: 'carbs', re: /저탄수|탄수화물\s*(이|가)?\s*(적|낮)|저당|당\s*(이|가)?\s*(적|낮)/ },
  { field: 'any', re: /영양\s*(소|가|이)?\s*(풍부|가득|균형)|균형\s*(잡힌|있는)|건강한|건강에\s*좋|포만감|다이어트에\s*(좋|효과|도움)|효과적|식이섬유|섬유질|비타민|미네랄/ },
];

/** 영양기준에 '추정'이 있으면 실제 상품 값이 아니라 비슷한 음식의 일반값이다. */
export function isEstimated(c: { nutritionBasis?: string | null }): boolean {
  return !!c.nutritionBasis?.includes('추정');
}

/**
 * reason에서 이 상품의 등록 영양 값으로 뒷받침되지 않는 영양 표현을 찾는다. 없으면 빈 배열.
 * 추정값 상품은 영양 정보가 없는 상품처럼 영양 특징 표현을 허용하지 않고,
 * 수치(kcal, g)를 말하면 '추정'을 함께 써야 한다.
 */
export function nutritionClaims(text: string, c: Candidate): string[] {
  const estimated = isEstimated(c);
  const known = estimated
    ? { protein: null, fat: null, calories: null, carbs: null }
    : { protein: c.protein, fat: c.fat, calories: c.calories, carbs: c.carbs };
  const hasAny = Object.values(known).some((v) => v != null);
  const found = CLAIMS.filter(({ field, re }) => re.test(text) && (field === 'any' ? !hasAny : known[field] == null)).map(
    ({ re }) => text.match(re)![0],
  );
  const number = text.match(/\d[\d,.]*\s*(kcal|g)/);
  if (estimated && number && !text.includes('추정')) found.push(number[0]);
  return found;
}

/** 받침이 있으면 '이', 없으면 '가' (예: 닭가슴살이, 프로틴이, 그릭이, 두부가). */
function subject(word: string) {
  const code = word.charCodeAt(word.length - 1) - 0xac00;
  return code >= 0 && code <= 11171 && code % 28 !== 0 ? '이' : '가';
}

/** 이유 문장에 가격·주소·할인이 들어가면 쓰지 않는다(화면에 지어낸 정보가 나가지 않게). */
function badReason(text: string) {
  return /https?:|www\.|\.com|\d[\d,]*\s*원|할인|별점|최저가|%/.test(text);
}

/** 오늘 남은 양. 목표에 없는 영양소는 null. */
function remaining(eaten: Nutrients, goal: Goal) {
  const left = (k: 'carbs' | 'protein' | 'fat') =>
    goal[k] == null ? null : Math.round(goal[k] - eaten[k]);
  return {
    calories: Math.round(goal.calories - eaten.calories),
    carbs: left('carbs'),
    protein: left('protein'),
    fat: left('fat'),
  };
}

/**
 * 상품 하나의 규칙 점수와 이유. 영양 정보가 있으면 남은 칼로리·단백질과 비교하고,
 * 없으면 종류와 이름으로만 판단한다. 이유에는 서버가 계산한 숫자와 등록된 이름·종류만 쓴다.
 */
function judge(c: Candidate, eaten: Nutrients, goal: Goal) {
  const left = remaining(eaten, goal);
  const proteinShort = left.protein != null && goal.protein ? left.protein / goal.protein >= 0.2 : null;
  let score = 0;
  let reason = `오늘 식단에 더해 보기 좋은 ${c.type} 상품이에요`;

  // [보강·하우정] 추천 이유의 칼로리 숫자에 쉼표(앱 패널의 1,550과 같게)
  if (c.calories != null) {
    // 영양 정보가 있으면 남은 칼로리 안에 들어오는지 본다
    if (c.calories <= Math.max(left.calories, 0)) {
      score += 3;
      const basis = c.nutritionBasis ? `${c.nutritionBasis} ` : '';
      reason = `${basis}${c.calories.toLocaleString('en-US')}kcal라 오늘 남은 ${left.calories.toLocaleString('en-US')}kcal 안에 들어와요`;
    }
  } else if (left.calories >= 500) {
    if (c.type === '밀키트') {
      score += 3;
      reason = `오늘 ${left.calories.toLocaleString('en-US')}kcal가 남아 한 끼로 챙기기 좋은 밀키트예요`;
    } else if (c.type === '식재료') score += 1;
  } else if (left.calories > 0) {
    if (c.type === '간식') {
      score += 3;
      reason = `남은 칼로리가 ${left.calories.toLocaleString('en-US')}kcal라 가볍게 곁들이기 좋은 간식이에요`;
    } else if (c.type === '식재료') score += 1;
  } else if (c.type === '간식') {
    score += 1;
    reason = '오늘은 목표 칼로리를 넘어서 간식 위주로 골랐어요';
  }

  // 단백질 판단: 값이 있으면 값으로, 없으면 이름으로(이때 문장은 이름만 근거로 쓴다)
  // 추정값은 영양 특징의 근거로 쓰지 않는다(값이 없는 상품처럼 이름으로만)
  const estimated = isEstimated(c);
  const proteinByValue =
    !estimated && c.protein != null && c.calories ? (c.protein * 4) / c.calories >= 0.3 : false;
  const nameWord = c.protein == null || estimated ? c.name.match(PROTEIN_WORDS)?.[0] : undefined;
  if ((proteinByValue || nameWord) && proteinShort !== false) {
    score += 2;
    const need = proteinShort && left.protein != null ? `오늘 단백질이 ${left.protein}g 부족해 ` : '';
    reason = proteinByValue
      ? `${need}단백질 ${c.protein}g이 들어 있는 상품이에요`.trimStart()
      : `${need}이름에 '${nameWord}'${subject(nameWord!)} 들어간 상품을 골랐어요`;
  }
  if (LIGHT_WORDS.test(c.name)) score += 1;
  return { score, reason };
}

/** 규칙 기반 이유 문장. Gemini 이유를 쓸 수 없을 때의 기본 문장으로도 쓴다. */
export function ruleReason(c: Candidate, eaten: Nutrients, goal: Goal): string {
  return judge(c, eaten, goal).reason;
}

/** 규칙으로 고른다. */
export function pickByRule(
  candidates: Candidate[],
  eaten: Nutrients,
  goal: Goal,
  count = RULE_PICKS,
  diet: Diet = 'mixed',
): Pick[] {
  const scored = candidates.map((c) => {
    const { score, reason } = judge(c, eaten, goal);
    return { id: c.id, type: c.type, reason, score: score + (prefers(diet, c.type) ? DIET_BONUS : 0) };
  });
  scored.sort((a, b) => b.score - a.score || a.id - b.id);

  // 한 종류만 몰리지 않게 처음에는 종류마다 2개까지(선호 종류는 3개까지), 모자라면 나머지에서 채운다
  const picked: typeof scored = [];
  const perType = new Map<string, number>();
  for (const s of scored) {
    if (picked.length >= count) break;
    if ((perType.get(s.type) ?? 0) >= (prefers(diet, s.type) ? 3 : 2)) continue;
    picked.push(s);
    perType.set(s.type, (perType.get(s.type) ?? 0) + 1);
  }
  for (const s of scored) {
    if (picked.length >= count) break;
    if (!picked.includes(s)) picked.push(s);
  }
  return picked.map(({ id, reason }) => ({ id, reason }));
}

/**
 * Gemini 응답 검사.
 * - 후보에 없는 id, 중복, 이유가 비거나 가격·주소가 든 것은 버린다.
 * - 등록 영양 값으로 뒷받침되지 않는 영양 표현이 있으면 이유만 기본 문장(fallback)으로 바꾼다.
 */
export function cleanAiPicks(
  raw: unknown,
  candidates: Map<number, Candidate>,
  fallback: (c: Candidate) => string,
): { picks: Pick[]; replaced: number } {
  const picks: Pick[] = [];
  let replaced = 0;
  if (!Array.isArray(raw)) return { picks, replaced };
  for (const item of raw) {
    if (picks.length >= MAX_PICKS) break;
    if (typeof item !== 'object' || item === null) continue;
    const { productId, reason } = item as Record<string, unknown>;
    if (typeof productId !== 'number' || !Number.isInteger(productId)) continue;
    const c = candidates.get(productId);
    if (!c || picks.some((p) => p.id === productId)) continue;
    if (typeof reason !== 'string') continue;
    let text = reason.replace(/\s+/g, ' ').trim().slice(0, REASON_MAX);
    if (!text || badReason(text)) continue;
    if (nutritionClaims(text, c).length) {
      text = fallback(c);
      replaced++;
    }
    picks.push({ id: productId, reason: text });
  }
  return { picks, replaced };
}

/** AI 결과를 먼저 쓰고, 4개보다 적으면 규칙 결과로 채운다. 최대 6개. */
export function mergePicks(ai: Pick[], rule: Pick[]): Pick[] {
  const result = ai.slice(0, MAX_PICKS);
  for (const r of rule) {
    if (result.length >= MIN_PICKS) break;
    if (!result.some((p) => p.id === r.id)) result.push(r);
  }
  return result;
}

/**
 * 선호 종류의 상품을 앞으로 옮긴다. 같은 무리 안에서는 원래 순서(AI → 규칙)를 지킨다.
 * Gemini가 선호를 따르지 않아도 순서에는 반드시 반영된다. mixed면 그대로.
 */
export function orderByDiet(picks: Pick[], typeOf: (id: number) => string | undefined, diet: Diet): Pick[] {
  const first = picks.filter((p) => prefers(diet, typeOf(p.id) ?? ''));
  return [...first, ...picks.filter((p) => !first.includes(p))];
}

/** refresh 때 빼는 최근 추천 횟수 */
export const RECENT_ROUNDS = 2;

/**
 * refresh면 최근 추천(history: 오래된 것부터, 최대 RECENT_ROUNDS번)의 상품을 뺀다.
 * 빼고 나서 4개가 안 되면 가장 오래전에 추천한 상품부터 하나씩 다시 후보에 넣는다.
 * 두 번 다 나온 상품은 더 최근에 추천한 것으로 본다.
 */
export function candidatesFor<T extends { id: number }>(active: T[], history: number[][] | undefined): T[] {
  const recent = (history ?? []).slice(-RECENT_ROUNDS);
  const lastSeen = new Map<number, number>(); // 상품 id → 마지막으로 추천한 순번(클수록 최근)
  recent.forEach((ids, round) => ids.forEach((id, i) => lastSeen.set(id, round * 1000 + i)));
  if (!lastSeen.size) return active;

  const excluded = new Set(lastSeen.keys());
  const oldestFirst = [...lastSeen.entries()].sort((a, b) => a[1] - b[1]).map(([id]) => id);
  const activeIds = new Set(active.map((p) => p.id));
  for (const id of oldestFirst) {
    if (active.length - [...excluded].filter((x) => activeIds.has(x)).length >= MIN_PICKS) break;
    excluded.delete(id);
  }
  return active.filter((p) => !excluded.has(p.id));
}

/** Gemini에 보낼 상품 한 줄. 가격·주소·판매처는 보내지 않는다. */
export function describeCandidate(c: Candidate): string {
  const parts = [
    c.calories != null ? `${c.calories}kcal` : null,
    c.carbs != null ? `탄 ${c.carbs}g` : null,
    c.protein != null ? `단 ${c.protein}g` : null,
    c.fat != null ? `지 ${c.fat}g` : null,
  ].filter(Boolean);
  const nutrition = parts.length
    ? parts.join(' · ') + (c.nutritionBasis ? ` (${c.nutritionBasis})` : '')
    : '영양 정보 없음';
  return `${c.id} | ${c.name} | ${c.type} | ${nutrition}`;
}
