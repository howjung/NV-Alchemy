import 'reflect-metadata';
import { plainToInstance } from 'class-transformer';
import { validateSync } from 'class-validator';
import { CreateOrderDto } from './dto/order.dto';
import { Order } from './entities/order.entity';
import { checkUsePoints, orderAmount, orderName, withPayAmount } from './order-rules';
import { PayOrderDto } from './dto/order.dto';
import { OrdersService } from './orders.service';
import { Product } from '../shop/entities/product.entity';
import { CrewReward } from '../crews/entities/crew-reward.entity';
import { PointUsage } from '../streak/entities/point-usage.entity';
import { RecordDay } from '../streak/entities/record-day.entity';
import { User } from '../users/entities/user.entity';

describe('주문 규칙', () => {
  it('금액은 서버 가격 × 수량 합계', () => {
    expect(
      orderAmount([
        { price: 12900, quantity: 2 },
        { price: 62560, quantity: 1 },
      ]),
    ).toBe(88360);
  });

  it('주문 이름: 하나면 그대로, 여러 개면 "외 N건", 100자 이내', () => {
    expect(orderName(['닭가슴살 1kg'])).toBe('닭가슴살 1kg');
    expect(orderName(['닭가슴살 1kg', '그릭요거트', '밀키트'])).toBe('닭가슴살 1kg 외 2건');
    const long = orderName(['가'.repeat(150), '나']);
    expect(long.length).toBeLessThanOrEqual(100);
    expect(long.endsWith(' 외 1건')).toBe(true);
  });

  it('주문 요청에는 금액 칸이 없다(보내도 버림), 수량은 1~99', () => {
    const errors = (body: object) =>
      validateSync(plainToInstance(CreateOrderDto, body), { whitelist: true }).length;
    expect(errors({ items: [{ productId: 1, quantity: 1 }] })).toBe(0);
    expect(errors({ items: [] })).toBeGreaterThan(0);
    expect(errors({ items: [{ productId: 1, quantity: 0 }] })).toBeGreaterThan(0);
    expect(errors({ items: [{ productId: 1, quantity: 100 }] })).toBeGreaterThan(0);
    const dto = plainToInstance(CreateOrderDto, { items: [{ productId: 1, quantity: 1 }], amount: 10 });
    validateSync(dto, { whitelist: true });
    expect('amount' in dto).toBe(false);
  });
});

describe('포인트 사용 규칙', () => {
  it('1P = 1원, 최소 사용 금액 없이 0P·1P도 된다', () => {
    expect(checkUsePoints(0, 0, 12900)).toBeNull();
    expect(checkUsePoints(1, 1, 12900)).toBeNull();
    expect(checkUsePoints(3000, 3000, 3000)).toBeNull(); // 전액 사용 → 결제 금액 0원
  });

  it('보유 포인트나 결제 금액을 넘으면 거절한다', () => {
    expect(checkUsePoints(3001, 3000, 12900)).toBe('보유 포인트보다 많이 쓸 수 없어요.');
    expect(checkUsePoints(12901, 20000, 12900)).toBe('결제 금액보다 많이 쓸 수 없어요.');
    expect(checkUsePoints(-1, 3000, 12900)).toBe('사용할 포인트를 확인해 주세요.');
    expect(checkUsePoints(1.5, 3000, 12900)).toBe('사용할 포인트를 확인해 주세요.');
  });

  it('최종 결제 금액 = 상품 금액 − 사용 포인트', () => {
    expect(withPayAmount({ amount: 12900, pointsUsed: 3000 })).toMatchObject({ pointsUsed: 3000, payAmount: 9900 });
    expect(withPayAmount({ amount: 12900 })).toMatchObject({ pointsUsed: 0, payAmount: 12900 });
  });

  it('결제 요청의 usePoints는 0 이상의 정수만, 없어도 된다', () => {
    const errors = (body: object) => validateSync(plainToInstance(PayOrderDto, body)).length;
    expect(errors({})).toBe(0);
    expect(errors({ usePoints: 0 })).toBe(0);
    expect(errors({ usePoints: 1 })).toBe(0);
    expect(errors({ usePoints: -1 })).toBeGreaterThan(0);
    expect(errors({ usePoints: 1.5 })).toBeGreaterThan(0);
    expect(errors({ usePoints: '100' })).toBeGreaterThan(0);
  });
});

/** DB 대신 메모리에서 주문·상품·장바구니·포인트를 흉내 낸다(서비스가 쓰는 메서드만). */
function fakeDb() {
  const products = [
    { id: 1, name: '그릭요거트', price: 12900, isActive: true },
    { id: 2, name: '닭가슴살 1kg', price: 62560, isActive: true },
    { id: 3, name: '판매 끝난 간식', price: 5000, isActive: false },
    { id: 4, name: '생수', price: 1000, isActive: true },
  ];
  const orders: (Order & { items: { productId: number }[] })[] = [];
  let cart = [
    { userId: 7, productId: 1 },
    { userId: 7, productId: 2 },
    { userId: 7, productId: 9 },
  ];
  const match = (row: Record<string, unknown>, where: Record<string, unknown>) =>
    Object.entries(where).every(([k, v]) => {
      if (v && typeof v === 'object' && '_value' in v) {
        const op = v as { _type: string; _value: unknown };
        return op._type === 'in' ? (op._value as unknown[]).includes(row[k]) : row[k] !== op._value;
      }
      return row[k] === v;
    });
  // user 7: 식단 기록 2일(10P) + 크루 리워드 20P + 시연용 적립 3000P = 3030P
  const tables = new Map<unknown, Record<string, unknown>[]>([
    [RecordDay, [{ userId: 7, date: '2026-12-01' }, { userId: 7, date: '2026-12-02' }]],
    [CrewReward, [{ userId: 7, date: '2026-12-02', reason: '크루 인증', amount: 20 }]],
    [PointUsage, [{ id: 1, userId: 7, date: '2026-12-03', reason: '시연용 적립', amount: 3000 }]],
  ]);
  const rows = (entity: unknown) => (entity === Product ? products : (tables.get(entity) ?? [])) as never[];
  const m = {
    findBy: async (entity: unknown, where: Record<string, unknown>) => rows(entity).filter((p) => match(p, where)),
    find: async (entity: unknown, { where }: { where: Record<string, unknown> }) =>
      rows(entity).filter((p) => match(p, where)),
    insert: async (entity: unknown, row: Record<string, unknown>) => {
      tables.get(entity)!.push(row);
    },
    create: (_: unknown, data: object) => ({ ...data }),
    save: async (o: Order) => {
      const saved = { ...o, id: orders.length + 1, createdAt: new Date(), paidAt: null } as never;
      orders.push(saved);
      return saved;
    },
    update: async (_: unknown, where: Record<string, unknown>, set: object) => {
      const rows = orders.filter((o) => match(o as never, where));
      rows.forEach((o) => Object.assign(o, set));
      return { affected: rows.length };
    },
    findOne: async (entity: unknown, { where }: { where: Record<string, unknown> }) =>
      entity === User ? { id: where.id } : (orders.find((o) => match(o as never, where)) ?? null),
    delete: async (_: unknown, where: Record<string, unknown>) => {
      cart = cart.filter((c) => !match(c, where));
    },
  };
  const dataSource = { transaction: (cb: (mgr: typeof m) => unknown) => cb(m) };
  return {
    service: new OrdersService(dataSource as never),
    orders,
    cart: () => cart,
    usages: () => tables.get(PointUsage)!,
  };
}

describe('주문 · 모의 결제 (OrdersService)', () => {
  it('금액은 서버 가격으로 계산하고 READY로 만든다', async () => {
    const db = fakeDb();
    const order = await db.service.create(7, {
      items: [
        { productId: 1, quantity: 2 },
        { productId: 2, quantity: 1 },
      ],
      fromCart: true,
    });
    expect(order).toMatchObject({ status: 'READY', amount: 88360, orderName: '그릭요거트 외 1건', fromCart: true });
    expect(order.items).toHaveLength(2);
  });

  it('판매 중이 아닌 상품이나 같은 상품 두 번은 거절한다', async () => {
    const db = fakeDb();
    await expect(db.service.create(7, { items: [{ productId: 3, quantity: 1 }] })).rejects.toThrow(
      '판매가 끝났거나 없는 상품이 있어요.',
    );
    await expect(
      db.service.create(7, {
        items: [
          { productId: 1, quantity: 1 },
          { productId: 1, quantity: 2 },
        ],
      }),
    ).rejects.toThrow('같은 상품이 두 번 들어 있어요.');
  });

  it('모의 결제: PAID + paidAt, 장바구니에서 산 상품만 빼고, 두 번은 결제되지 않는다', async () => {
    const db = fakeDb();
    const order = await db.service.create(7, {
      items: [
        { productId: 1, quantity: 2 },
        { productId: 2, quantity: 1 },
      ],
      fromCart: true,
    });
    const paid = await db.service.pay(7, order.id);
    expect(paid.status).toBe('PAID');
    expect(paid.paidAt).toBeInstanceOf(Date);
    expect(db.cart()).toEqual([{ userId: 7, productId: 9 }]);
    await expect(db.service.pay(7, order.id)).rejects.toThrow('이미 결제된 주문이에요.');
  });

  it('남의 주문은 결제할 수 없다(없는 주문처럼)', async () => {
    const db = fakeDb();
    const order = await db.service.create(7, { items: [{ productId: 1, quantity: 1 }] });
    await expect(db.service.pay(8, order.id)).rejects.toThrow('주문을 찾을 수 없어요.');
    expect(db.orders[0].status).toBe('READY');
  });

  it('장바구니에서 만든 주문이 아니면 장바구니는 그대로', async () => {
    const db = fakeDb();
    const order = await db.service.create(7, { items: [{ productId: 1, quantity: 1 }] });
    await db.service.pay(7, order.id);
    expect(db.cart()).toHaveLength(3);
  });

  it('포인트를 쓰면 결제 금액에서 빼고, 포인트 내역에 "주문 결제 사용"으로 남긴다', async () => {
    const db = fakeDb();
    const order = await db.service.create(7, { items: [{ productId: 1, quantity: 1 }] });
    expect(order).toMatchObject({ amount: 12900, pointsUsed: 0, payAmount: 12900 });
    const paid = await db.service.pay(7, order.id, 3000);
    expect(paid).toMatchObject({ status: 'PAID', amount: 12900, pointsUsed: 3000, payAmount: 9900 });
    expect(db.usages().at(-1)).toMatchObject({
      userId: 7,
      orderId: order.id,
      reason: '주문 결제 사용',
      amount: -3000,
    });
  });

  it('보유 포인트를 전부 쓸 수 있고(1P 단위), 결제 금액이 0원이 될 수도 있다', async () => {
    const db = fakeDb();
    const big = await db.service.create(7, { items: [{ productId: 2, quantity: 1 }] });
    expect((await db.service.pay(7, big.id, 3030)).payAmount).toBe(62560 - 3030);

    const db2 = fakeDb();
    const cheap = await db2.service.create(7, { items: [{ productId: 4, quantity: 1 }] });
    await expect(db2.service.pay(7, cheap.id, 1001)).rejects.toThrow('결제 금액보다 많이 쓸 수 없어요.');
    expect((await db2.service.pay(7, cheap.id, 1000)).payAmount).toBe(0);
  });

  it('보유 포인트나 결제 금액을 넘으면 400, 주문은 READY로 남고 차감도 없다', async () => {
    const db = fakeDb();
    const order = await db.service.create(7, { items: [{ productId: 1, quantity: 1 }] });
    await expect(db.service.pay(7, order.id, 3031)).rejects.toThrow('보유 포인트보다 많이 쓸 수 없어요.');
    expect(db.orders[0].status).toBe('READY');
    expect(db.usages()).toHaveLength(1);
  });

  it('이미 쓴 포인트는 잔액에서 빠져서 다음 결제에서 다시 쓸 수 없다', async () => {
    const db = fakeDb();
    const first = await db.service.create(7, { items: [{ productId: 1, quantity: 1 }] });
    const second = await db.service.create(7, { items: [{ productId: 1, quantity: 1 }] });
    await db.service.pay(7, first.id, 3000);
    await expect(db.service.pay(7, second.id, 31)).rejects.toThrow('보유 포인트보다 많이 쓸 수 없어요.');
    expect((await db.service.pay(7, second.id, 30)).payAmount).toBe(12870);
  });

  it('이미 결제된 주문은 포인트를 넣어도 409이고 다시 빠지지 않는다', async () => {
    const db = fakeDb();
    const order = await db.service.create(7, { items: [{ productId: 1, quantity: 1 }] });
    await db.service.pay(7, order.id, 100);
    await expect(db.service.pay(7, order.id, 100)).rejects.toThrow('이미 결제된 주문이에요.');
    expect(db.usages()).toHaveLength(2);
  });
});
