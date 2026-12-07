import { Controller, Get, Query } from '@nestjs/common';
import { FoodsService } from './foods.service';

@Controller('foods')
export class FoodsController {
  constructor(private readonly foods: FoodsService) {}

  @Get() // GET /foods?q=김치 (로그인 필요)
  search(@Query('q') q = '') {
    return this.foods.search(String(q).trim()); // ?q=a&q=b 처럼 배열로 와도 문자열로 만든다
  }
}
