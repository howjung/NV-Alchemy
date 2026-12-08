import {
  Controller,
  INestApplication,
  Put,
  UploadedFile,
} from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { App } from 'supertest/types';
import { PHOTO_TOO_LARGE, PhotoUpload } from './photo-upload';

// 게시물·프로필 사진 API와 같은 데코레이터를 단 시험용 API
@Controller('test')
class PhotoTestController {
  @Put('photo')
  @PhotoUpload()
  put(@UploadedFile() image?: { buffer: Buffer }) {
    return { size: image?.buffer.length ?? 0 };
  }
}

describe('사진 업로드 한도 (@PhotoUpload)', () => {
  let app: INestApplication<App>;

  beforeAll(async () => {
    const moduleRef = await Test.createTestingModule({
      controllers: [PhotoTestController],
    }).compile();
    app = moduleRef.createNestApplication({ logger: false });
    await app.init();
  });
  afterAll(() => app.close());

  it('5MB까지는 받는다', async () => {
    const res = await request(app.getHttpServer())
      .put('/test/photo')
      .attach('image', Buffer.alloc(5 * 1024 * 1024), 'a.jpg');
    expect(res.status).toBe(200);
    expect(res.body).toEqual({ size: 5 * 1024 * 1024 });
  });

  it('5MB를 넘으면 413 + "사진이 너무 커요. 5MB 이하로 올려 주세요."', async () => {
    const res = await request(app.getHttpServer())
      .put('/test/photo')
      .attach('image', Buffer.alloc(5 * 1024 * 1024 + 1), 'a.jpg');
    expect(res.status).toBe(413);
    expect(res.body).toEqual({
      statusCode: 413,
      message: PHOTO_TOO_LARGE,
      error: 'Payload Too Large',
    });
    expect(PHOTO_TOO_LARGE).toBe('사진이 너무 커요. 5MB 이하로 올려 주세요.');
  });
});
