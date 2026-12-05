import { Body, Controller, Get, Param, ParseIntPipe, Post } from '@nestjs/common';
import { UserId } from '../auth/user-id.decorator';
import { CreateSubscriptionDto } from './dto/create-subscription.dto';
import { SubscriptionsService } from './subscriptions.service';

// 데모 정기 구독 (로그인 필요). 첫 회만 모의 결제하고 자동 결제는 없다.
@Controller('subscriptions')
export class SubscriptionsController {
  constructor(private readonly subscriptions: SubscriptionsService) {}

  // POST /subscriptions { productId, quantity, cycle: '1주'|'2주'|'4주' }
  // 응답: { subscription(ACTIVE), order(첫 회, PAID) }
  @Post()
  create(@UserId() userId: number, @Body() dto: CreateSubscriptionDto) {
    return this.subscriptions.create(userId, dto);
  }

  // GET /subscriptions : 내 구독(최근 순)
  @Get()
  list(@UserId() userId: number) {
    return this.subscriptions.list(userId);
  }

  // POST /subscriptions/:id/cancel : ACTIVE → CANCELED (이미 해지됐으면 409)
  @Post(':id/cancel')
  cancel(@UserId() userId: number, @Param('id', ParseIntPipe) id: number) {
    return this.subscriptions.cancel(userId, id);
  }
}
