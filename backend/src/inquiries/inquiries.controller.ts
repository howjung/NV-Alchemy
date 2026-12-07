import { Body, Controller, Post } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { UserId } from '../auth/user-id.decorator';
import { CreateInquiryDto } from './dto/create-inquiry.dto';
import { Inquiry } from './entities/inquiry.entity';

// 저장 한 줄이라 service 없이 controller에서 바로 저장한다
@Controller('inquiries')
export class InquiriesController {
  constructor(@InjectRepository(Inquiry) private inquiries: Repository<Inquiry>) {}

  @Post()
  async create(@UserId() userId: number, @Body() dto: CreateInquiryDto) {
    const { id } = await this.inquiries.save({ userId, content: dto.content.trim() });
    return { id };
  }
}
