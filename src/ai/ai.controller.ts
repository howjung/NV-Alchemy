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
  food(@UploadedFile() image?: { buffer: Buffer; mimetype: string }) {
    if (!image) throw new BadRequestException('사진을 올려 주세요.');
    if (!['image/jpeg', 'image/png'].includes(image.mimetype)) {
      throw new BadRequestException('JPG 또는 PNG 사진만 올릴 수 있어요.');
    }
    return this.ai.analyzeFood(image.buffer, image.mimetype);
  }
}
