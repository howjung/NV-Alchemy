import {
  BadRequestException,
  ConflictException,
  Injectable,
  Logger,
  NotFoundException,
} from '@nestjs/common';
import { InjectDataSource } from '@nestjs/typeorm';
import { DataSource, EntityManager, In, Not } from 'typeorm';
import { CartItem } from '../cart/entities/cart-item.entity';
import { Product } from '../shop/entities/product.entity';
import { PointUsage } from '../streak/entities/point-usage.entity';
import { POINT_USE_REASON, pointHistory } from '../streak/point-balance';
import { todayKst } from '../streak/streak';
import { User } from '../users/entities/user.entity';
import { CreateOrderDto } from './dto/order.dto';
import { Order } from './entities/order.entity';
import { OrderItem } from './entities/order-item.entity';
import { checkUsePoints, orderAmount, orderName, withPayAmount } from './order-rules';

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
      { status: 'PAID', paidAt: new Date(), pointsUsed: usePoints },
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
    this.logger.log(
      `모의 결제 완료 order ${order.id} ${order.amount}원, 포인트 ${usePoints}P 사용 (user ${userId})`,
    );
    return withPayAmount(order);
  }

  /** 내 주문 내역(결제 끝난 것만, 최근 순, 상품 포함). */
  async list(userId: number) {
    const orders = await this.dataSource.getRepository(Order).find({
      where: { userId, status: Not('READY') },
      relations: { items: true },
      order: { createdAt: 'DESC', items: { id: 'ASC' } },
    });
    return orders.map(withPayAmount);
  }
}
