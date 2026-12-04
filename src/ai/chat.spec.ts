import { jest } from '@jest/globals';
import { HttpException, ServiceUnavailableException } from '@nestjs/common';
import { AiService, CHAT_DAILY_LIMIT } from './ai.service';

describe('식단 채팅', () => {
  const goal = { calories: 2000, carbs: 250, protein: 100, fat: 60 };
  const ask = { goal, messages: [{ role: 'user' as const, text: '저녁 뭐 먹지?' }] };
  const meals = { findBy: jest.fn(async () => [
    { mealType: '점심', foodName: '비빔밥', calories: 600, carbs: 90, protein: 20, fat: 15 },
  ]) };
  const make = () => new AiService(meals as never, { get: () => 'k' } as never);
  const gemini = (ok = true) =>
    jest.spyOn(globalThis, 'fetch').mockResolvedValue({
      ok,
      status: ok ? 200 : 503,
      json: async () => ({ candidates: [{ content: { parts: [{ text: '닭가슴살 샐러드를 드셔 보세요.' }] } }] }),
    } as Response);

  afterEach(() => jest.restoreAllMocks());

  it('오늘 기록을 시스템 지시문에 넣고 답과 남은 횟수를 돌려준다', async () => {
    const spy = gemini();
    await expect(make().chat(1, ask)).resolves.toEqual({
      reply: '닭가슴살 샐러드를 드셔 보세요.',
      remaining: CHAT_DAILY_LIMIT - 1,
    });
    const body = JSON.parse((spy.mock.calls[0][1] as RequestInit).body as string);
    expect(body.systemInstruction.parts[0].text).toContain('점심 비빔밥(600kcal)');
    expect(body.contents).toEqual([{ role: 'user', parts: [{ text: '저녁 뭐 먹지?' }] }]);
  });

  it('하루 한도를 넘으면 429, 실패한 질문은 세지 않는다', async () => {
    const service = make();
    gemini(false);
    await expect(service.chat(1, ask)).rejects.toThrow(ServiceUnavailableException);
    gemini();
    for (let i = 0; i < CHAT_DAILY_LIMIT; i++) await service.chat(1, ask);
    await expect(service.chat(1, ask)).rejects.toThrow(HttpException);
    await expect(service.chat(2, ask)).resolves.toMatchObject({ remaining: CHAT_DAILY_LIMIT - 1 });
  });
});
