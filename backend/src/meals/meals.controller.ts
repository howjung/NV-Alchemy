import {
  BadRequestException, Body, Controller, Delete, Get, Param, ParseIntPipe, Patch, Post, Put, Query,
  StreamableFile, UploadedFile,
} from '@nestjs/common';
import { imageMime } from '../ai/image-mime';
import { PhotoUpload } from '../photo-upload';
import { UserId } from '../auth/user-id.decorator';
import { CreateMealDto } from './dto/create-meal.dto';
import { UpdateMealDto } from './dto/update-meal.dto';
import { FindMealsQueryDto } from './dto/find-meals-query.dto';
import { MealsService } from './meals.service';

@Controller('meals')
export class MealsController {
  constructor(private readonly meals: MealsService) {}

  @Post()
  create(@UserId() userId: number, @Body() dto: CreateMealDto) {
    return this.meals.create(userId, dto);
  }

  @Get()
  findAll(@UserId() userId: number, @Query() query: FindMealsQueryDto) {
    return this.meals.findAll(userId, query.recordedDate);
  }

  @Get(':id')
  findOne(@UserId() userId: number, @Param('id', ParseIntPipe) id: number) {
    return this.meals.findOne(userId, id);
  }

  @Patch(':id')
  update(@UserId() userId: number, @Param('id', ParseIntPipe) id: number, @Body() dto: UpdateMealDto) {
    return this.meals.update(userId, id, dto);
  }

  // [보강·하우정] 식단 사진(내 기록만). multipart의 image 칸, 5MB를 넘으면 413(photo-upload.ts)
  @Put(':id/photo')
  @PhotoUpload()
  setPhoto(
    @UserId() userId: number,
    @Param('id', ParseIntPipe) id: number,
    @UploadedFile() image?: { buffer: Buffer },
  ) {
    if (!image) throw new BadRequestException('사진을 올려 주세요.');
    if (!imageMime(image.buffer)) throw new BadRequestException('JPG 또는 PNG 사진만 올릴 수 있어요.');
    return this.meals.setPhoto(userId, id, image.buffer);
  }

  @Get(':id/photo')
  async photo(@UserId() userId: number, @Param('id', ParseIntPipe) id: number) {
    const photo = await this.meals.getPhoto(userId, id);
    return new StreamableFile(photo, { type: imageMime(photo) ?? 'image/jpeg' });
  }

  @Delete(':id')
  remove(@UserId() userId: number, @Param('id', ParseIntPipe) id: number) {
    return this.meals.remove(userId, id);
  }
}
