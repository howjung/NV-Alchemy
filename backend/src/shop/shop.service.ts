import { Injectable, Logger } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { failure, URL as GEMINI_URL } from '../ai/ai.service';
import { Nutrients } from '../ai/tip';
import { Meal } from '../meals/entities/meal.entity';
import { todayKst } from '../streak/streak';
import { RecommendationQueryDto } from './dto/recommendation-query.dto';
import { Product } from './entities/product.entity';
import {
  Candidate,
  candidatesFor,
  cleanAiPicks,
  describeCandidate,
  Diet,
  dietPrompt,
  Goal,
  MAX_PICKS,
  mergePicks,
  MIN_PICKS,
  orderByDiet,
  pickByRule,
  RECENT_ROUNDS,
  ruleReason,
} from './recommend';

@Injectable()
export class ShopService {
  private readonly logger = new Logger(ShopService.name);
  // 사용자별 최근 추천 id 목록(오래된 것부터, 최대 RECENT_ROUNDS번). refresh 때 뺀다
  // shortcut: 서버 메모리라 재시작하면 사라진다
  private history = new Map<number, number[][]>();

  constructor(
    @InjectRepository(Product) private products: Repository<Product>,
    @InjectRepository(Meal) private meals: Repository<Meal>,
    private config: ConfigService,
  ) {}

  /** 등록된 판매 중 상품 전체(검색·종류 필터는 앱에서 한다. 상품 수가 적어서). */
  activeProducts() {
    return this.products.find({ where: { isActive: true }, order: { id: 'ASC' } });
  }

  async recommendations(userId: number, query: RecommendationQueryDto) {
    const active = await this.products.find({ where: { isActive: true }, order: { id: 'ASC' } });
    if (!active.length) return [];

    // 앱이 보낸 목표를 그대로 쓴다(홈 화면에 보이는 목표와 같게)
    const goal: Goal = {
      calories: query.calories,
      carbs: query.carbs,
      protein: query.protein,
      fat: query.fat,
    };
    const rows = await this.meals.findBy({ userId, recordedDate: todayKst() });
    const eaten = rows.reduce<Nutrients>(
      (sum, m) => ({
        calories: sum.calories + m.calories,
        carbs: sum.carbs + m.carbs,
        protein: sum.protein + m.protein,
        fat: sum.fat + m.fat,
      }),
      { calories: 0, carbs: 0, protein: 0, fat: 0 },
    );

    const candidates = candidatesFor(active, query.refresh ? this.history.get(userId) : undefined);
    const diet = query.diet ?? 'mixed';
    const rule = pickByRule(candidates, eaten, goal, undefined, diet);
    const ai = await this.askGemini(candidates, rows, eaten, goal, diet);
    const typeOf = new Map(candidates.map((c) => [c.id, c.type]));
    const picks = orderByDiet(mergePicks(ai ?? [], rule), (id) => typeOf.get(id), diet);
    this.logger.log(
      `추천 ${picks.length}개 (user ${userId}, ${ai?.length ? `gemini ${Math.min(ai.length, MAX_PICKS)}개` : '규칙'}${query.refresh ? ', refresh' : ''}${diet !== 'mixed' ? `, ${diet}` : ''})`,
    );
    const recent = [...(this.history.get(userId) ?? []), picks.map((p) => p.id)];
    this.history.set(userId, recent.slice(-RECENT_ROUNDS));

    const byId = new Map(active.map((p) => [p.id, p]));
    return picks.map((p) => ({ product: byId.get(p.id)!, reason: p.reason }));
  }

  /** Gemini에게 후보 중에서 고르게 한다. 받는 것은 productId와 reason뿐. 실패하면 null. */
  private async askGemini(candidates: Candidate[], rows: Meal[], eaten: Nutrients, goal: Goal, diet: Diet = 'mixed') {
    const key = this.config.get<string>('GEMINI_API_KEY');
    if (!key) return null;
    const macro = (label: string, k: 'carbs' | 'protein' | 'fat') =>
      goal[k] != null ? `${label} ${Math.round(eaten[k])}/${goal[k]}g` : null;
    const prompt = [
      '너는 다이어트 식단 앱의 쇼핑 도우미야. 아래 상품 목록에서만 골라.',
      `하루 목표와 오늘 먹은 양: 칼로리 ${Math.round(eaten.calories)}/${goal.calories}kcal` +
        [macro('탄수화물', 'carbs'), macro('단백질', 'protein'), macro('지방', 'fat')]
          .filter(Boolean)
          .map((s) => `, ${s}`)
          .join(''),
      `오늘 먹은 음식: ${rows.length ? rows.map((m) => `${m.mealType} ${m.foodName}`).join(', ') : '아직 기록 없음'}`,
      '상품 목록 (id | 이름 | 종류 | 영양):',
      ...candidates.map(describeCandidate),
      `오늘 남은 목표를 채우기 좋은 상품을 ${MIN_PICKS}~${MAX_PICKS}개 골라 productId와 reason을 답해.`,
      ...[dietPrompt(diet)].filter((line): line is string => line != null), // mixed면 줄이 없다
      // [보강·하우정] 앱 말투(해요체)에 맞춘다(예전엔 "적합합니다"처럼 합니다체가 나옴)
      'productId는 위 목록의 id만 써. reason은 한국어 한 문장, 40자 이내, "~예요/~해요"로 끝내.',
      '가격, 할인, 별점, 판매처, 주소(URL)는 말하지 마. 목록에 없는 영양 수치는 지어내지 마.',
      '상품의 영양이 "영양 정보 없음"이면 고단백, 저지방, 저칼로리, 단백질이 풍부함, 건강함 같은 영양 특징을 말하지 말고,' +
        ' 사용자의 오늘 식단과 목표 기준으로만 이유를 써. (예: "오늘 칼로리가 많이 남아 한 끼로 고르기 좋아요")',
      '영양 정보가 있는 상품은 목록에 적힌 값만 근거로 영양 표현을 써.',
      '영양 값 뒤 괄호의 기준량(예: 100g당)이 있으면, 수치를 말할 때 기준량도 함께 써.',
      '기준량에 "추정"이 있는 상품은 비슷한 음식의 일반값이라, 고단백·저지방 같은 영양 특징을 말하지 말고' +
        ' 칼로리를 말할 때는 "추정"을 꼭 붙여. (예: "1인분 추정 498kcal라 남은 칼로리 안에 들어와요")',
    ].join('\n');
    try {
      const res = await fetch(GEMINI_URL, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-goog-api-key': key },
        body: JSON.stringify({
          contents: [{ parts: [{ text: prompt }] }],
          generationConfig: {
            thinkingConfig: { thinkingLevel: 'low' },
            responseMimeType: 'application/json',
            responseSchema: {
              type: 'ARRAY',
              items: {
                type: 'OBJECT',
                properties: { productId: { type: 'INTEGER' }, reason: { type: 'STRING' } },
                required: ['productId', 'reason'],
              },
            },
          },
        }),
        signal: AbortSignal.timeout(15_000),
      });
      if (!res.ok) throw new Error(await failure(res));
      const data = (await res.json()) as {
        candidates?: { content?: { parts?: { text?: string; thought?: boolean }[] } }[];
      };
      const text = (data.candidates?.[0]?.content?.parts ?? [])
        .filter((p) => !p.thought)
        .map((p) => p.text ?? '')
        .join('');
      const { picks, replaced } = cleanAiPicks(
        JSON.parse(text),
        new Map(candidates.map((c) => [c.id, c])),
        (c) => ruleReason(c, eaten, goal),
      );
      if (!picks.length) throw new Error('쓸 수 있는 추천이 없음');
      if (replaced) this.logger.log(`근거 없는 영양 표현 ${replaced}개를 기본 문장으로 바꿈`);
      return picks;
    } catch (e) {
      this.logger.warn(`쇼핑 추천 Gemini 실패, 규칙으로 고름: ${(e as Error).message}`); // 키는 남기지 않는다
      return null;
    }
  }
}
