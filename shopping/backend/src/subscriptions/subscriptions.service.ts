import { ConflictException, Injectable, Logger, NotFoundException } from '@nestjs/common';
import { InjectDataSource } from '@nestjs/typeorm';
import { DataSource } from 'typeorm';
import { OrdersService } from '../orders/orders.service';
import { CreateSubscriptionDto } from './dto/create-subscription.dto';
import { Subscription } from './entities/subscription.entity';

// 데모 정기 구독: 첫 회 주문 + 모의 결제 + 구독 등록을 한 트랜잭션으로 처리한다(중간에 실패하면 모두 취소).
// 이후 자동 결제는 하지 않는다.
@Injectable()
export class SubscriptionsService {
  private readonly logger = new Logger(SubscriptionsService.name);

  constructor(
    @InjectDataSource() private dataSource: DataSource,
    private orders: OrdersService,
  ) {}

  create(userId: number, dto: CreateSubscriptionDto) {
    return this.dataSource.transaction(async (m) => {
      const active = await m.findOneBy(Subscription, { userId, productId: dto.productId, status: 'ACTIVE' });
      if (active) throw new ConflictException('이미 구독 중인 상품이에요.');

      // 판매 중인 상품인지, 금액은 OrdersService가 서버 가격으로 확인·계산한다
      const order = await this.orders.createIn(m, userId, {
        items: [{ productId: dto.productId, quantity: dto.quantity }],
        fromCart: false,
      });
      const paid = await this.orders.payIn(m, userId, order.id);
      const item = paid.items[0];
      const subscription = await m.save(
        m.create(Subscription, {
          userId,
          productId: dto.productId,
          productName: item.productName,
          price: item.price,
          quantity: dto.quantity,
          cycle: dto.cycle,
          status: 'ACTIVE',
          firstOrderId: paid.id,
        }),
      );
      this.logger.log(`데모 구독 시작 ${subscription.id} (user ${userId}, ${dto.cycle})`);
      return { subscription, order: paid };
    });
  }

  /** 내 구독(최근 순). */
  list(userId: number) {
    return this.dataSource.getRepository(Subscription).find({ where: { userId }, order: { createdAt: 'DESC' } });
  }

  /** 해지: 내 구독이고 ACTIVE일 때만. */
  async cancel(userId: number, id: number) {
    const repo = this.dataSource.getRepository(Subscription);
    const result = await repo.update({ id, userId, status: 'ACTIVE' }, { status: 'CANCELED', canceledAt: new Date() });
    const subscription = await repo.findOneBy({ id, userId });
    if (!subscription) throw new NotFoundException('구독을 찾을 수 없어요.');
    if (!result.affected) throw new ConflictException('이미 해지된 구독이에요.');
    return subscription;
  }
}
