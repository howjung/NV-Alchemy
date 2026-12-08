import 'reflect-metadata';
import { ValidationPipe } from '@nestjs/common';
import { LoginDto } from './auth/dto/login.dto';
import { CreateOrderDto, PayOrderDto } from './orders/dto/order.dto';
import {
  VALIDATION_FALLBACK,
  validationException,
  validationMessage,
} from './validation-error';

// main.ts와 같은 설정의 입력 검사
const pipe = new ValidationPipe({
  whitelist: true,
  transform: true,
  exceptionFactory: validationException,
});
const check = (metatype: new () => object, value: object) =>
  pipe.transform(value, { type: 'body', metatype }).then(
    () => null,
    (e: { getStatus(): number; getResponse(): object }) => ({
      status: e.getStatus(),
      body: e.getResponse(),
    }),
  );

describe('입력 검사 오류 문구', () => {
  it('영어 기본 문구만 있으면 "입력값을 확인해 주세요."', () => {
    expect(
      validationMessage([
        {
          property: 'q',
          constraints: { max: 'quantity must not be greater than 99' },
        },
      ]),
    ).toBe(VALIDATION_FALLBACK);
    expect(validationMessage([])).toBe(VALIDATION_FALLBACK);
  });

  it('DTO에 단 한국어 문구는 그대로(중첩된 항목 안의 문구도 찾는다)', () => {
    expect(
      validationMessage([
        { property: 'a', constraints: { isInt: 'a must be an integer' } },
        {
          property: 'items',
          children: [
            {
              property: '0',
              children: [
                { property: 'b', constraints: { x: '숫자로 적어 주세요.' } },
              ],
            },
          ],
        },
      ]),
    ).toBe('숫자로 적어 주세요.');
  });

  it('실제 ValidationPipe: 영어 문구 DTO는 400 + 한 문장', async () => {
    expect(await check(PayOrderDto, { usePoints: -1 })).toEqual({
      status: 400,
      body: {
        statusCode: 400,
        message: '입력값을 확인해 주세요.',
        error: 'Bad Request',
      },
    });
    // 목록 안 항목(수량 100) 오류도 같은 문장
    expect(
      await check(CreateOrderDto, { items: [{ productId: 1, quantity: 100 }] }),
    ).toMatchObject({
      body: { message: '입력값을 확인해 주세요.' },
    });
    expect(await check(PayOrderDto, { usePoints: 10 })).toBeNull();
  });

  it('실제 ValidationPipe: 한국어 문구를 단 DTO는 그 문구', async () => {
    expect(
      await check(LoginDto, { email: 'not-an-email', password: 'pw123456' }),
    ).toMatchObject({
      status: 400,
      body: { message: '이메일 형식이 올바르지 않아요.' },
    });
  });
});
