import {
  BadRequestException,
  ConflictException,
  Injectable,
  Logger,
  NotFoundException,
} from '@nestjs/common';
import { InjectDataSource } from '@nestjs/typeorm';
import { DataSource, EntityManager, In, MoreThan, Not } from 'typeorm';
import { CartItem } from '../cart/entities/cart-item.entity';
import { Product } from '../shop/entities/product.entity';
import { PointUsage } from '../streak/entities/point-usage.entity';
import { POINT_REFUND_REASON, POINT_USE_REASON, pointHistory } from '../streak/point-balance';
import { Subscription } from '../subscriptions/entities/subscription.entity';
import { todayKst } from '../streak/streak';
import { User } from '../users/entities/user.entity';
import { CreateOrderDto } from './dto/order.dto';
import { Order } from './entities/order.entity';
import { OrderItem } from './entities/order-item.entity';
import { STAGE, catchUpDelivery, notifyCanceled, notifyPaid } from './order-notify';
import {
  cancelDeadlinePaidAfter,
  cancelProblem,
  checkUsePoints,
  orderAmount,
  orderName,
  toOrderView,
  withPayAmount,
} from './order-rules';

// 앱 안 모의 결제. 실제 결제 회사를 부르지 않고 주문 상태만 PAID로 바꾼다.
// createIn / payIn은 구독(첫 회 주문 + 결제를 한 트랜잭션으로)에서도 쓴다(구독은 포인트를 쓰지 않음).
@Injectable()
export class OrdersService {
  private readonly logger = new Logger(OrdersService.name);

  constructor(@InjectDataSource() private dataSource: DataSource) {}

  /** 결제 전 주문(READY)을 만든다. 금액은 서버의 상품 가격으로만 계산한다. */
  create(userId: number, dto: CreateOrderDto) {
    return this.dataSource.transaction((m) => this.createIn(m, userId, dto));
  }

  async createIn(m: EntityManager, userId: number, dto: CreateOrderDto) {
    const ids = dto.items.map((i) => i.productId);
    if (new Set(ids).size !== ids.length) throw new BadRequestException('같은 상품이 두 번 들어 있어요.');
    const found = await m.findBy(Product, { id: In(ids), isActive: true });
    const byId = new Map(found.map((p) => [p.id, p]));
    if (byId.size !== ids.length) throw new BadRequestException('판매가 끝났거나 없는 상품이 있어요.');

    const lines = dto.items.map((i) => {
      const p = byId.get(i.productId)!;
      return { productId: p.id, productName: p.name, price: p.price, quantity: i.quantity };
    });
    const order = m.create(Order, {
      userId,
      orderName: orderName(lines.map((l) => l.productName)),
      amount: orderAmount(lines),
      pointsUsed: 0,
      fromCart: dto.fromCart ?? false,
      status: 'READY',
      items: lines.map((l) => m.create(OrderItem, l)),
    });
    return withPayAmount(await m.save(order));
  }

  /**
   * 모의 결제: 내 주문이고 READY일 때만 PAID. 같은 주문은 두 번 결제되지 않는다.
   * [usePoints]만큼 포인트를 쓴다(1P = 1원). 차감 기록과 결제는 같은 트랜잭션이라 함께 되거나 함께 취소된다.
   */
  pay(userId: number, id: number, usePoints = 0) {
    return this.dataSource.transaction((m) => this.payIn(m, userId, id, usePoints));
  }

  async payIn(m: EntityManager, userId: number, id: number, usePoints = 0) {
    if (usePoints > 0) {
      // 같은 사람의 포인트 결제를 한 줄로 세운다(동시에 두 건을 결제해 잔액보다 많이 빠지는 것을 막음)
      await m.findOne(User, { where: { id: userId }, lock: { mode: 'pessimistic_write' } });
    }
    const before = await m.findOne(Order, { where: { id, userId } });
    if (!before) throw new NotFoundException('주문을 찾을 수 없어요.');
    if (before.status !== 'READY') throw new ConflictException('이미 결제된 주문이에요.');
    if (usePoints > 0) {
      const { balance } = await pointHistory(m, userId);
      const problem = checkUsePoints(usePoints, balance, before.amount);
      if (problem) throw new BadRequestException(problem);
    }

    // 조건(READY)을 걸고 바꿔서, 동시에 두 번 눌러도 한 번만 바뀐다
    const result = await m.update(
      Order,
      { id, userId, status: 'READY' },
      { status: 'PAID', paidAt: new Date(), pointsUsed: usePoints, notifiedStage: STAGE.PAID },
    );
    if (!result.affected) throw new ConflictException('이미 결제된 주문이에요.');
    if (usePoints > 0) {
      await m.insert(PointUsage, {
        userId,
        orderId: id,
        date: todayKst(),
        reason: POINT_USE_REASON,
        amount: -usePoints,
      });
    }
    const order = (await m.findOne(Order, { where: { id, userId }, relations: { items: true } }))!;
    if (order.fromCart) {
      await m.delete(CartItem, { userId, productId: In(order.items.map((i) => i.productId)) });
    }
    await notifyPaid(m, userId, order);
    this.logger.log(
      `모의 결제 완료 order ${order.id} ${order.amount}원, 포인트 ${usePoints}P 사용 (user ${userId})`,
    );
    return toOrderView(order);
  }

  /** 내 주문 내역(결제 끝난 것만, 최근 순, 상품 포함). 지난 배송 단계 알림을 먼저 만든다. */
  async list(userId: number) {
    await this.catchUp(userId);
    const orders = await this.dataSource.getRepository(Order).find({
      where: { userId, status: Not('READY') },
      relations: { items: true },
      order: { createdAt: 'DESC', items: { id: 'ASC' } },
    });
    return orders.map(toOrderView);
  }

  /** 내 주문 상세(결제 끝난 것만). 상품 사진·종류는 지금 상품 정보에서 붙인다. */
  async findOne(userId: number, id: number) {
    await this.catchUp(userId);
    return this.detailIn(this.dataSource.manager, userId, id);
  }

  /** 시각이 지난 배송 단계 알림 만들기(order-notify.ts). 알림 목록(GET /notifications)에서도 부른다. */
  catchUp(userId: number, now = new Date()) {
    return this.dataSource.transaction((m) => catchUpDelivery(m, userId, now));
  }

  private async detailIn(m: EntityManager, userId: number, id: number) {
    const order = await m.findOne(Order, {
      where: { id, userId, status: Not('READY') },
      relations: { items: true },
      order: { items: { id: 'ASC' } },
    });
    if (!order) throw new NotFoundException('주문을 찾을 수 없어요.');
    const products = await m.findBy(Product, { id: In(order.items.map((i) => i.productId)) });
    const byId = new Map(products.map((p) => [p.id, p]));
    return {
      ...toOrderView(order),
      fromSubscription: await this.isSubscriptionOrder(m, userId, id),
      items: order.items.map((item) => ({
        ...item,
        imageUrl: byId.get(item.productId)?.imageUrl ?? null,
        type: byId.get(item.productId)?.type ?? null,
      })),
    };
  }

  /** 구독 첫 회 주문인지. 이런 주문은 주문 취소 대신 구독 해지로 관리한다. */
  private async isSubscriptionOrder(m: EntityManager, userId: number, id: number) {
    return !!(await m.findOneBy(Subscription, { userId, firstOrderId: id }));
  }

  /**
   * 주문 취소: 배송 중 전(결제 2분 미만)까지만. 쓴 포인트는 '주문 취소 환급'으로 돌려준다.
   * 상태 변경과 환급은 한 트랜잭션이라 함께 되거나 함께 취소된다.
   */
  cancel(userId: number, id: number) {
    return this.dataSource.transaction(async (m) => {
      const order = await m.findOne(Order, { where: { id, userId, status: Not('READY') } });
      if (!order) throw new NotFoundException('주문을 찾을 수 없어요.');
      if (await this.isSubscriptionOrder(m, userId, id)) {
        throw new ConflictException('구독 주문은 구독 해지로 관리해요.');
      }
      const now = new Date();
      const problem = cancelProblem(order, now);
      if (problem) throw new ConflictException(problem);

      // 조건(PAID, 배송 시작 전)을 걸고 바꿔서, 두 번 눌러도 한 번만 취소·환급된다
      const result = await m.update(
        Order,
        { id, userId, status: 'PAID', paidAt: MoreThan(cancelDeadlinePaidAfter(now)) },
        { status: 'CANCELED', canceledAt: now },
      );
      if (!result.affected) throw new ConflictException('이미 취소됐거나 배송이 시작된 주문이에요.');
      if (order.pointsUsed > 0) {
        await m.insert(PointUsage, {
          userId,
          orderId: id,
          date: todayKst(),
          reason: POINT_REFUND_REASON,
          amount: order.pointsUsed,
        });
      }
      await notifyCanceled(m, userId, order);
      this.logger.log(`주문 취소 order ${id}, 포인트 ${order.pointsUsed}P 환급 (user ${userId})`);
      return this.detailIn(m, userId, id);
    });
  }
}
