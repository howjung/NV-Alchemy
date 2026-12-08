import {
  ArgumentsHost,
  Catch,
  ExceptionFilter,
  PayloadTooLargeException,
  UseFilters,
  UseInterceptors,
  applyDecorators,
} from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import type { Response } from 'express';

// 게시물·프로필 사진 업로드(multipart의 image 칸). 앱이 1280px·화질 85로 줄여 보내서 보통 1MB 아래다.
export const PHOTO_MAX_MB = 5;
export const photoTooLarge = (maxMb: number) => `사진이 너무 커요. ${maxMb}MB 이하로 올려 주세요.`;
export const PHOTO_TOO_LARGE = photoTooLarge(PHOTO_MAX_MB);

// 한도를 넘으면 multer가 영어 'File too large'(413)를 내므로 한국어 문구로 바꾼다.
@Catch(PayloadTooLargeException)
export class PhotoTooLargeFilter implements ExceptionFilter {
  constructor(private readonly maxMb: number = PHOTO_MAX_MB) {}

  catch(_: PayloadTooLargeException, host: ArgumentsHost) {
    host.switchToHttp().getResponse<Response>().status(413).json({
      statusCode: 413,
      message: photoTooLarge(this.maxMb),
      error: 'Payload Too Large',
    });
  }
}

/** 사진 한 장 받기: image 칸, maxMb(기본 5MB)까지. 넘으면 413 + 한국어 안내. */
export const PhotoUpload = (maxMb: number = PHOTO_MAX_MB) =>
  applyDecorators(
    UseInterceptors(
      FileInterceptor('image', {
        limits: { fileSize: maxMb * 1024 * 1024 },
      }),
    ),
    UseFilters(new PhotoTooLargeFilter(maxMb)),
  );
