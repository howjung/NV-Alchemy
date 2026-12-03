import { BadRequestException, Controller, Get, Post, Query, UploadedFile, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { UserId } from '../auth/user-id.decorator';
import { AiService } from './ai.service';
import { TipQueryDto } from './dto/tip-query.dto';

@Controller('ai')
export class AiController {
  constructor(private readonly ai: AiService) {}

  @Get('tip') // GET /ai/tip?calories=2442&carbs=256&protein=128&fat=64 (로그인 필요)
  tip(@UserId() userId: number, @Query() goal: TipQueryDto) {
    return this.ai.tip(userId, goal);
  }

  // POST /ai/food (로그인 필요). multipart의 image 칸에 JPG/PNG 사진, 10MB를 넘으면 multer가 413으로 거절
  @Post('food')
  @UseInterceptors(FileInterceptor('image', { limits: { fileSize: 10 * 1024 * 1024 } }))
  food(@UploadedFile() image?: { buffer: Buffer }) {
    if (!image) throw new BadRequestException('사진을 올려 주세요.');
    // 올린 쪽이 보낸 Content-Type은 믿지 않고, 파일 앞부분의 형식 표식으로 JPG/PNG를 가린다
    const head = image.buffer.subarray(0, 4);
    const mime = head.subarray(0, 3).equals(Buffer.from([0xff, 0xd8, 0xff]))
      ? 'image/jpeg'
      : head.equals(Buffer.from([0x89, 0x50, 0x4e, 0x47]))
        ? 'image/png'
        : null;
    if (!mime) throw new BadRequestException('JPG 또는 PNG 사진만 올릴 수 있어요.');
    return this.ai.analyzeFood(image.buffer, mime);
  }
}
