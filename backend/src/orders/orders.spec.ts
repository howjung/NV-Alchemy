import 'reflect-metadata';
import { plainToInstance } from 'class-transformer';
import { validateSync } from 'class-validator';
import { CreateOrderDto } from './dto/order.dto';
import { Order } from './entities/order.entity';
import { orderAmount, orderName } from './order-rules';
import { OrdersService } from './orders.service';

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

/** DB 대신 메모리에서 주문·상품·장바구니를 흉내 낸다(서비스가 쓰는 메서드만). */
function fakeDb() {
  const products = [
    { id: 1, name: '그릭요거트', price: 12900, isActive: true },
    { id: 2, name: '닭가슴살 1kg', price: 62560, isActive: true },
    { id: 3, name: '판매 끝난 간식', price: 5000, isActive: false },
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
  const m = {
    findBy: async (_: unknown, where: Record<string, unknown>) => products.filter((p) => match(p, where)),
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
    findOne: async (_: unknown, { where }: { where: Record<string, unknown> }) =>
      orders.find((o) => match(o as never, where)) ?? null,
    delete: async (_: unknown, where: Record<string, unknown>) => {
      cart = cart.filter((c) => !match(c, where));
    },
  };
  const dataSource = { transaction: (cb: (mgr: typeof m) => unknown) => cb(m) };
  return { service: new OrdersService(dataSource as never), orders, cart: () => cart };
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
});
