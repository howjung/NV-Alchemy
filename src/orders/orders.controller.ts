import { Body, Controller, Get, Param, ParseIntPipe, Post } from '@nestjs/common';
import { UserId } from '../auth/user-id.decorator';
import { CreateOrderDto } from './dto/order.dto';
import { OrdersService } from './orders.service';

// 주문 · 모의 결제 (로그인 필요). 실제 결제·배송은 일어나지 않는다.
@Controller('orders')
export class OrdersController {
  constructor(private readonly orders: OrdersService) {}

  // POST /orders { items: [{ productId, quantity }], fromCart? }
  // 응답: 주문(READY, 금액은 서버 계산) + items
  @Post()
  create(@UserId() userId: number, @Body() dto: CreateOrderDto) {
    return this.orders.create(userId, dto);
  }

  // POST /orders/:id/pay : 모의 결제. 내 주문 + READY일 때만 PAID(이미 결제됐으면 409)
  @Post(':id/pay')
  pay(@UserId() userId: number, @Param('id', ParseIntPipe) id: number) {
    return this.orders.pay(userId, id);
  }

  // GET /orders : 결제 끝난 내 주문(최근 순, 상품 포함)
  @Get()
  list(@UserId() userId: number) {
    return this.orders.list(userId);
  }
}
