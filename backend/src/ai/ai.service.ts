import {
  BadGatewayException,
  BadRequestException,
  HttpException,
  HttpStatus,
  Injectable,
  Logger,
  ServiceUnavailableException,
  UnprocessableEntityException,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { Meal } from '../meals/entities/meal.entity';
import { todayKst } from '../streak/streak';
import { ChatDto } from './dto/chat.dto';
import { TipQueryDto } from './dto/tip-query.dto';
import { Nutrients, pickTip, Tip } from './tip';

export const MODEL = 'gemini-3.1-flash-lite';
export const URL = `https://generativelanguage.googleapis.com/v1beta/models/${MODEL}:generateContent`;

export const CHAT_DAILY_LIMIT = 20; // 한 사람당 하루 질문 수(무료 사용량 보호, 제안값)

// 실패 사유를 로그로 남긴다. Gemini 오류 본문에는 요청한 키·내용이 들어 있지 않다.
export async function failure(res: Response) {
  const body = (await res.json().catch(() => null)) as { error?: { message?: string } } | null;
  return `Gemini ${res.status} ${body?.error?.message ?? ''}`.slice(0, 300);
}

@Injectable()
export class AiService {
  private readonly logger = new Logger(AiService.name);
  // 같은 날 같은 안내면 Gemini를 다시 부르지 않는다(사용량 절약). 날짜가 바뀌면 비운다
  // shortcut: 서버 메모리에만 둬서 재시작하면 사라진다. 사용자가 많아지면 DB나 Redis로
  private cache = new Map<string, string>();
  private cacheDate = '';
  // 오늘 사용자별 채팅 질문 수. shortcut: 서버 메모리라 재시작하면 0부터. 정확해야 하면 DB에 센다
  private chatCount = new Map<number, number>();
  private chatDate = '';

  constructor(
    @InjectRepository(Meal) private meals: Repository<Meal>,
    private config: ConfigService,
  ) {}

  async tip(userId: number, goal: TipQueryDto): Promise<Tip & { source: 'gemini' | 'rule' }> {
    const today = todayKst();
    const rows = await this.meals.findBy({ userId, recordedDate: today });
    const eaten = rows.length
      ? rows.reduce<Nutrients>(
          (sum, m) => ({
            calories: sum.calories + m.calories,
            carbs: sum.carbs + m.carbs,
            protein: sum.protein + m.protein,
            fat: sum.fat + m.fat,
          }),
          { calories: 0, carbs: 0, protein: 0, fat: 0 },
        )
      : null;
    const tip = pickTip(eaten, goal, rows.map((m) => m.mealType));
    if (tip.kind === 'none') return { ...tip, source: 'rule' };

    if (this.cacheDate !== today) {
      this.cache.clear();
      this.cacheDate = today;
    }
    const key = `${userId}:${tip.title}`;
    const cached = this.cache.get(key);
    if (cached) return { ...tip, body: cached, source: 'gemini' };

    const foods = rows.map((m) => `${m.mealType} ${m.foodName}`).join(', ');
    const body = await this.ask(tip.title, foods);
    if (!body) return { ...tip, source: 'rule' };
    this.cache.set(key, body);
    return { ...tip, body, source: 'gemini' };
  }

  /** Gemini에게 한 줄 조언을 받는다. 키가 없거나 실패하면 null(화면은 기본 문장을 쓴다). */
  private async ask(title: string, foods: string): Promise<string | null> {
    const key = this.config.get<string>('GEMINI_API_KEY');
    if (!key) return null;
    const prompt = [
      '너는 다이어트 식단 앱의 코치야.',
      `오늘 먹은 음식: ${foods}`,
      `오늘 상태: ${title}`,
      '이 상태를 고칠 다음 끼니 제안을 한국어 한 문장으로만 답해.',
      '25자 이내, "~해 보세요"로 끝내고, 숫자와 이모지는 쓰지 마.',
    ].join('\n');
    try {
      const res = await fetch(URL, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-goog-api-key': key },
        body: JSON.stringify({
          contents: [{ parts: [{ text: prompt }] }],
          generationConfig: { thinkingConfig: { thinkingLevel: 'low' } },
        }),
        signal: AbortSignal.timeout(10_000),
      });
      if (!res.ok) throw new Error(await failure(res));
      const data = (await res.json()) as {
        candidates?: { content?: { parts?: { text?: string; thought?: boolean }[] } }[];
      };
      const text = (data.candidates?.[0]?.content?.parts ?? [])
        .filter((p) => !p.thought)
        .map((p) => p.text ?? '')
        .join('')
        .trim()
        .split('\n')[0];
      // 너무 길거나 비면 쓰지 않는다(말풍선은 한 줄)
      return text && text.length <= 40 ? text : null;
    } catch (e) {
      this.logger.warn(`AI 한마디 실패: ${(e as Error).message}`); // 키는 로그에 남기지 않는다
      return null;
    }
  }

  /** 식단 채팅: 오늘 기록과 목표를 알려 주고 최근 대화를 이어서 답을 받는다. */
  async chat(userId: number, dto: ChatDto) {
    if (dto.messages.at(-1)!.role !== 'user') throw new BadRequestException('질문을 입력해 주세요.');
    const today = todayKst();
    if (this.chatDate !== today) {
      this.chatCount.clear();
      this.chatDate = today;
    }
    const used = this.chatCount.get(userId) ?? 0;
    if (used >= CHAT_DAILY_LIMIT) {
      throw new HttpException(
        `오늘 질문은 ${CHAT_DAILY_LIMIT}번까지예요. 내일 다시 물어봐 주세요.`,
        HttpStatus.TOO_MANY_REQUESTS,
      );
    }
    const unavailable = new ServiceUnavailableException('지금은 답할 수 없어요. 잠시 후 다시 물어봐 주세요.');
    const key = this.config.get<string>('GEMINI_API_KEY');
    if (!key) throw unavailable;

    const rows = await this.meals.findBy({ userId, recordedDate: today });
    const sum = (k: 'calories' | 'carbs' | 'protein' | 'fat') =>
      Math.round(rows.reduce((t, m) => t + m[k], 0));
    const g = dto.goal;
    const system = [
      '너는 다이어트 식단 앱 Antifreeze의 AI 코치야. 사용자의 오늘 기록을 보고 식단 질문에 답해.',
      `오늘 날짜: ${today}`,
      `하루 목표: ${g.calories}kcal, 탄수화물 ${g.carbs}g, 단백질 ${g.protein}g, 지방 ${g.fat}g`,
      rows.length
        ? `오늘 먹은 것: ${rows.map((m) => `${m.mealType} ${m.foodName}(${Math.round(m.calories)}kcal)`).join(', ')}`
        : '오늘 먹은 것: 아직 기록 없음',
      `오늘 합계: ${sum('calories')}kcal, 탄수화물 ${sum('carbs')}g, 단백질 ${sum('protein')}g, 지방 ${sum('fat')}g`,
      '규칙:',
      // [보강·하우정] 존댓말만 쓰면 합니다체가 섞여서 앱 말투인 해요체로 정한다
      '- 한국어 해요체("~해요", "~해 보세요")로, "~합니다/~바랍니다"는 쓰지 말고, 2~3문장(150자 안팎)으로 핵심만 답해. 추천은 1~2가지만. 마크다운 기호와 이모지는 쓰지 마.',
      '- 식단·영양·가벼운 운동 이야기만 해. 관련 없는 질문은 정중히 식단 이야기로 돌려.',
      '- 질병 진단, 약, 치료는 말하지 말고 전문가와 상담하라고 해.',
      '- 하루 1200kcal 미만, 끼니 거르기, 단식 같은 극단적인 방법은 권하지 마.',
    ].join('\n');

    try {
      const res = await fetch(URL, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-goog-api-key': key },
        body: JSON.stringify({
          systemInstruction: { parts: [{ text: system }] },
          contents: dto.messages.map((m) => ({ role: m.role, parts: [{ text: m.text }] })),
          generationConfig: { thinkingConfig: { thinkingLevel: 'low' }, maxOutputTokens: 600 },
        }),
        // 첫 요청이나 혼잡할 때 20초를 넘기기도 해서 30초까지 기다린다(앱은 70초)
        signal: AbortSignal.timeout(30_000),
      });
      if (!res.ok) throw new Error(await failure(res));
      const data = (await res.json()) as {
        candidates?: { content?: { parts?: { text?: string; thought?: boolean }[] } }[];
      };
      const reply = (data.candidates?.[0]?.content?.parts ?? [])
        .filter((p) => !p.thought)
        .map((p) => p.text ?? '')
        .join('')
        .trim();
      if (!reply) throw new Error('빈 응답');
      // 답을 받은 질문만 센다(실패한 질문으로 횟수를 잃지 않게)
      this.chatCount.set(userId, used + 1);
      return { reply, remaining: CHAT_DAILY_LIMIT - used - 1 };
    } catch (e) {
      this.logger.warn(`AI 채팅 실패: ${(e as Error).message}`);
      throw unavailable;
    }
  }

  /**
   * 음식 사진 한 장을 보고 음식 이름과 1인분 영양 추정치를 돌려준다. 사진은 저장하지 않는다.
   * 수치는 추정이라 앱이 "AI 추정치"로 보여 주고 사용자가 고치게 한다.
   */
  async analyzeFood(image: Buffer, mimeType: string) {
    const key = this.config.get<string>('GEMINI_API_KEY');
    if (!key) throw new ServiceUnavailableException('AI 분석을 쓸 수 없어요.');
    const prompt =
      '이 음식 사진을 분석해 JSON으로만 답해. 키: foodName(한국어 음식 이름), calories(kcal 정수), carbs(g), protein(g), fat(g). ' +
      '사진에 보이는 1인분 추정치다. 음식이 아니면 foodName을 빈 문자열로 하고 나머지는 0으로 해.';
    let text: string;
    try {
      const res = await fetch(URL, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-goog-api-key': key },
        body: JSON.stringify({
          contents: [{ parts: [{ inline_data: { mime_type: mimeType, data: image.toString('base64') } }, { text: prompt }] }],
          generationConfig: {
            responseMimeType: 'application/json',
            // 상대 협업자(kiminzae) 방식에서 가져온 응답 형식 고정. 값 검사는 아래에서 그대로 한다
            responseSchema: {
              type: 'OBJECT',
              properties: {
                foodName: { type: 'STRING' },
                calories: { type: 'INTEGER' },
                carbs: { type: 'NUMBER' },
                protein: { type: 'NUMBER' },
                fat: { type: 'NUMBER' },
              },
              required: ['foodName', 'calories', 'carbs', 'protein', 'fat'],
            },
          },
        }),
        signal: AbortSignal.timeout(20_000),
      });
      if (!res.ok) throw new Error(await failure(res));
      const data = (await res.json()) as {
        candidates?: { content?: { parts?: { text?: string; thought?: boolean }[] } }[];
      };
      text = (data.candidates?.[0]?.content?.parts ?? [])
        .filter((p) => !p.thought)
        .map((p) => p.text ?? '')
        .join('');
    } catch (e) {
      this.logger.warn(`사진 분석 실패: ${(e as Error).message}`); // 키·사진은 로그에 남기지 않는다
      throw new BadGatewayException('사진을 분석하지 못했어요. 잠시 후 다시 시도해 주세요.');
    }

    // 모델 답은 믿지 않고 형식을 검사한다(숫자가 아니거나 음수면 0)
    let parsed: Record<string, unknown> = {};
    try {
      parsed = JSON.parse(text) as Record<string, unknown>;
    } catch {
      // 아래에서 "알아보지 못했어요"로 처리한다
    }
    const foodName = typeof parsed.foodName === 'string' ? parsed.foodName.trim().slice(0, 50) : '';
    if (!foodName) throw new UnprocessableEntityException('음식을 알아보지 못했어요. 직접 입력해 주세요.');
    const whole = (v: unknown) => (typeof v === 'number' && Number.isFinite(v) && v > 0 ? Math.round(v) : 0);
    return {
      foodName,
      calories: whole(parsed.calories),
      carbs: whole(parsed.carbs),
      protein: whole(parsed.protein),
      fat: whole(parsed.fat),
    };
  }
}
