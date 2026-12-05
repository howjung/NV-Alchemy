import { jest } from '@jest/globals';
import { BadGatewayException, ServiceUnavailableException, UnprocessableEntityException } from '@nestjs/common';
import { AiService } from './ai.service';

describe('음식 사진 분석', () => {
  const image = Buffer.from('fake-image');
  const make = (key: string | null = 'k') => new AiService({} as never, { get: () => key ?? undefined } as never);
  // Gemini가 text 한 덩어리를 돌려주는 모양으로 fetch를 바꾼다
  const reply = (text: string, ok = true) =>
    jest.spyOn(globalThis, 'fetch').mockResolvedValue({
      ok,
      status: ok ? 200 : 503,
      json: async () => ({ candidates: [{ content: { parts: [{ text }] } }] }),
    } as Response);

  afterEach(() => jest.restoreAllMocks());

  it('음식 이름과 영양을 정수로 돌려준다', async () => {
    reply('{"foodName":" 김치찌개 ","calories":350.4,"carbs":30.6,"protein":15,"fat":18}');
    await expect(make().analyzeFood(image, 'image/jpeg')).resolves.toEqual({
      foodName: '김치찌개',
      calories: 350,
      carbs: 31,
      protein: 15,
      fat: 18,
    });
  });

  it('숫자가 아니거나 음수인 값은 0으로 만든다', async () => {
    reply('{"foodName":"밥","calories":"많이","carbs":-5,"protein":null}');
    await expect(make().analyzeFood(image, 'image/png')).resolves.toMatchObject({ calories: 0, carbs: 0, protein: 0, fat: 0 });
  });

  it('음식이 아니거나 JSON이 아니면 422', async () => {
    reply('{"foodName":"","calories":0}');
    await expect(make().analyzeFood(image, 'image/png')).rejects.toThrow(UnprocessableEntityException);
    reply('죄송하지만 분석할 수 없어요');
    await expect(make().analyzeFood(image, 'image/png')).rejects.toThrow(UnprocessableEntityException);
  });

  it('Gemini가 실패하면 502, 키가 없으면 503', async () => {
    reply('', false);
    await expect(make().analyzeFood(image, 'image/png')).rejects.toThrow(BadGatewayException);
    await expect(make(null).analyzeFood(image, 'image/png')).rejects.toThrow(ServiceUnavailableException);
  });
});
