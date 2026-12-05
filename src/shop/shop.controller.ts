import { Controller, Get, Query } from '@nestjs/common';
import { UserId } from '../auth/user-id.decorator';
import { RecommendationQueryDto } from './dto/recommendation-query.dto';
import { ShopService } from './shop.service';

@Controller('shop')
export class ShopController {
  constructor(private readonly shop: ShopService) {}

  // GET /shop/products (로그인 필요): 판매 중(isActive) 등록 상품 전체, id 순
  @Get('products')
  products() {
    return this.shop.activeProducts();
  }

  // GET /shop/recommendations?refresh=true&calories=2000&carbs=250&protein=60&fat=50 (로그인 필요, calories 필수)
  // 응답: [{ product: {등록 상품 전체 칸}, reason }] 4~6개. 등록 상품이 없으면 []
  @Get('recommendations')
  recommendations(@UserId() userId: number, @Query() query: RecommendationQueryDto) {
    return this.shop.recommendations(userId, query);
  }
}
