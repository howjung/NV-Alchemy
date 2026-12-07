import { Body, Controller, Delete, Get, Param, ParseIntPipe, Patch, Post } from '@nestjs/common';
import { UserId } from '../auth/user-id.decorator';
import { CartService } from './cart.service';
import { AddCartItemDto, UpdateCartItemDto } from './dto/cart.dto';

// 장바구니 (로그인 필요). 바꾸는 API는 모두 바뀐 뒤의 장바구니 전체를 돌려준다.
// 항목: { id, userId, productId, quantity, createdAt, product: {등록 상품 전체 칸} }
@Controller('cart')
export class CartController {
  constructor(private readonly cart: CartService) {}

  @Get()
  list(@UserId() userId: number) {
    return this.cart.list(userId);
  }

  @Post()
  add(@UserId() userId: number, @Body() dto: AddCartItemDto) {
    return this.cart.add(userId, dto);
  }

  @Patch(':id')
  update(@UserId() userId: number, @Param('id', ParseIntPipe) id: number, @Body() dto: UpdateCartItemDto) {
    return this.cart.update(userId, id, dto);
  }

  @Delete(':id')
  remove(@UserId() userId: number, @Param('id', ParseIntPipe) id: number) {
    return this.cart.remove(userId, id);
  }
}
