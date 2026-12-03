import { jest } from '@jest/globals';
import { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AiController } from './ai.controller';
import { AiService } from './ai.service';

// 컨트롤러만 띄워 업로드 경계(사진 없음·형식·크기)를 확인한다. 로그인 검사와 Gemini 호출은 가짜
describe('POST /ai/food 업로드', () => {
  let app: INestApplication;
  const analyzeFood = jest.fn(async (_image: Buffer, _mime: string) => ({ foodName: '김치찌개' }));

  beforeAll(async () => {
    const module = await Test.createTestingModule({
      controllers: [AiController],
      providers: [{ provide: AiService, useValue: { analyzeFood } }],
    }).compile();
    app = module.createNestApplication();
    await app.init();
  });
  afterAll(() => app.close());
  beforeEach(() => analyzeFood.mockClear());

  const send = () => request(app.getHttpServer()).post('/ai/food');

  const jpeg = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00]);
  const png = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d]);

  it('JPG 사진을 올리면 분석 결과를 돌려준다', async () => {
    const res = await send().attach('image', jpeg, { filename: 'a.jpg', contentType: 'image/jpeg' }).expect(201);
    expect(res.body).toEqual({ foodName: '김치찌개' });
    expect(analyzeFood).toHaveBeenCalledWith(expect.any(Buffer), 'image/jpeg');
  });

  it('Content-Type이 octet-stream이어도 파일 내용으로 JPG·PNG를 알아본다', async () => {
    await send().attach('image', jpeg, { filename: 'a.jpg', contentType: 'application/octet-stream' }).expect(201);
    await send().attach('image', png, { filename: 'a.png', contentType: 'application/octet-stream' }).expect(201);
    expect(analyzeFood.mock.calls.map((c) => c[1])).toEqual(['image/jpeg', 'image/png']);
  });

  it('사진이 없으면 400', async () => {
    await send().field('x', '1').expect(400);
  });

  it('JPG·PNG가 아니면 400이고, 헤더만 image/jpeg로 속여도 분석하지 않는다', async () => {
    await send().attach('image', Buffer.from('GIF89a'), { filename: 'a.gif', contentType: 'image/gif' }).expect(400);
    await send().attach('image', Buffer.from('not an image'), { filename: 'a.jpg', contentType: 'image/jpeg' }).expect(400);
    expect(analyzeFood).not.toHaveBeenCalled();
  });

  it('10MB를 넘으면 413이고 분석하지 않는다', async () => {
    const big = Buffer.alloc(10 * 1024 * 1024 + 1);
    await send().attach('image', big, { filename: 'a.jpg', contentType: 'image/jpeg' }).expect(413);
    expect(analyzeFood).not.toHaveBeenCalled();
  });
});
