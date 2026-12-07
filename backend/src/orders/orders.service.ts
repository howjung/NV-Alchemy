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
import { CreateOrderDto } from './dto/order.dto';
import { Order } from './entities/order.entity';
import { OrderItem } from './entities/order-item.entity';
import { orderAmount, orderName } from './order-rules';

// 앱 안 모의 결제. 실제 결제 회사를 부르지 않고 주문 상태만 PAID로 바꾼다.
// createIn / payIn은 구독(첫 회 주문 + 결제를 한 트랜잭션으로)에서도 쓴다.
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
      fromCart: dto.fromCart ?? false,
      status: 'READY',
      items: lines.map((l) => m.create(OrderItem, l)),
    });
    return m.save(order);
  }

  /** 모의 결제: 내 주문이고 READY일 때만 PAID. 같은 주문은 두 번 결제되지 않는다. */
  pay(userId: number, id: number) {
    return this.dataSource.transaction((m) => this.payIn(m, userId, id));
  }

  async payIn(m: EntityManager, userId: number, id: number) {
    // 조건(READY)을 걸고 바꿔서, 동시에 두 번 눌러도 한 번만 바뀐다
    const result = await m.update(
      Order,
      { id, userId, status: 'READY' },
      { status: 'PAID', paidAt: new Date() },
    );
    const order = await m.findOne(Order, { where: { id, userId }, relations: { items: true } });
    if (!order) throw new NotFoundException('주문을 찾을 수 없어요.');
    if (!result.affected) throw new ConflictException('이미 결제된 주문이에요.');
    if (order.fromCart) {
      await m.delete(CartItem, { userId, productId: In(order.items.map((i) => i.productId)) });
    }
    this.logger.log(`모의 결제 완료 order ${order.id} ${order.amount}원 (user ${userId})`);
    return order;
  }

  /** 내 주문 내역(결제 끝난 것만, 최근 순, 상품 포함). */
  list(userId: number) {
    return this.dataSource.getRepository(Order).find({
      where: { userId, status: Not('READY') },
      relations: { items: true },
      order: { createdAt: 'DESC', items: { id: 'ASC' } },
    });
  }
}
