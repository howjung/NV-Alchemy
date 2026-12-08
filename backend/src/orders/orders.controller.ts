import { Body, Controller, Get, Param, ParseIntPipe, Post } from '@nestjs/common';
import { UserId } from '../auth/user-id.decorator';
import { CreateOrderDto, PayOrderDto } from './dto/order.dto';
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

  // POST /orders/:id/pay { usePoints? } : 모의 결제. 내 주문 + READY일 때만 PAID(이미 결제됐으면 409)
  // 포인트가 보유·결제 금액보다 많으면 400. 응답에 pointsUsed, payAmount(최종 결제 금액)
  @Post(':id/pay')
  pay(@UserId() userId: number, @Param('id', ParseIntPipe) id: number, @Body() dto: PayOrderDto) {
    return this.orders.pay(userId, id, dto?.usePoints ?? 0);
  }

  // GET /orders : 결제 끝난 내 주문(최근 순, 상품 포함). 배송 단계 시각(shippingAt, deliveredAt) 포함
  @Get()
  list(@UserId() userId: number) {
    return this.orders.list(userId);
  }

  // GET /orders/:id : 내 주문 상세. 상품마다 imageUrl·type, 구독 첫 회 주문인지(fromSubscription)
  @Get(':id')
  findOne(@UserId() userId: number, @Param('id', ParseIntPipe) id: number) {
    return this.orders.findOne(userId, id);
  }

  // POST /orders/:id/cancel : 배송 중 전(결제 2분 미만)까지만 취소. 쓴 포인트는 '주문 취소 환급'으로 돌려준다
  // 이미 취소·배송 시작·구독 첫 회 주문이면 409
  @Post(':id/cancel')
  cancel(@UserId() userId: number, @Param('id', ParseIntPipe) id: number) {
    return this.orders.cancel(userId, id);
  }
}
