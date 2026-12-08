import 'reflect-metadata';
import { plainToInstance } from 'class-transformer';
import { validateSync } from 'class-validator';
import { CreateOrderDto } from './dto/order.dto';
import { Order } from './entities/order.entity';
import {
  cancelProblem,
  checkUsePoints,
  deliveryTimes,
  orderAmount,
  orderName,
  toOrderView,
  withPayAmount,
} from './order-rules';
import { Subscription } from '../subscriptions/entities/subscription.entity';
import { PayOrderDto } from './dto/order.dto';
import { OrdersService } from './orders.service';
import { Product } from '../shop/entities/product.entity';
import { CrewReward } from '../crews/entities/crew-reward.entity';
import { PointUsage } from '../streak/entities/point-usage.entity';
import { RecordDay } from '../streak/entities/record-day.entity';
import { User } from '../users/entities/user.entity';
import { Notification } from '../notifications/entities/notification.entity';
import { catchUpDelivery, dueDeliveryNotes, orderNote } from './order-notify';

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

describe('모의 배송 단계 · 취소 규칙', () => {
  const paidAt = new Date('2026-12-08T03:00:00.000Z');
  const after = (ms: number) => new Date(paidAt.getTime() + ms);

  it('결제 2분 뒤 배송 중, 3분 뒤 배송 완료. 결제 전이면 시각 없음', () => {
    expect(deliveryTimes(paidAt)).toEqual({
      shippingAt: new Date('2026-12-08T03:02:00.000Z'),
      deliveredAt: new Date('2026-12-08T03:03:00.000Z'),
    });
    expect(deliveryTimes(null)).toEqual({ shippingAt: null, deliveredAt: null });
    expect(toOrderView({ amount: 1000, pointsUsed: 100, paidAt })).toMatchObject({
      payAmount: 900,
      shippingAt: new Date('2026-12-08T03:02:00.000Z'),
    });
  });

  it('취소는 배송 중 전(결제 2분 미만)까지만: 1분 59초 가능, 2분부터 불가', () => {
    const paid = { status: 'PAID', paidAt };
    const shipped = '배송이 시작돼서 취소할 수 없어요.';
    expect(cancelProblem(paid, after(0))).toBeNull();
    expect(cancelProblem(paid, after(119_000))).toBeNull(); // 1분 59초
    expect(cancelProblem(paid, after(119_999))).toBeNull();
    expect(cancelProblem(paid, after(120_000))).toBe(shipped); // 2분 (배송 중)
    expect(cancelProblem(paid, after(180_000))).toBe(shipped); // 3분 (배송 완료)
    expect(cancelProblem({ status: 'CANCELED', paidAt }, after(0))).toBe('이미 취소된 주문이에요.');
    expect(cancelProblem({ status: 'READY', paidAt: null }, after(0))).toBe('결제된 주문만 취소할 수 있어요.');
  });
});

/** DB 대신 메모리에서 주문·상품·장바구니·포인트를 흉내 낸다(서비스가 쓰는 메서드만). */
function fakeDb() {
  const products = [
    { id: 1, name: '그릭요거트', price: 12900, isActive: true, type: '간식', imageUrl: 'assets/p01.jpg' },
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
        if (op._type === 'in') return (op._value as unknown[]).includes(row[k]);
        if (op._type === 'moreThan') return (row[k] as Date) > (op._value as Date);
        return row[k] !== op._value; // Not
      }
      return row[k] === v;
    });
  // user 7: 식단 기록 2일(10P) + 크루 리워드 20P + 시연용 적립 3000P = 3030P
  const tables = new Map<unknown, Record<string, unknown>[]>([
    [RecordDay, [{ userId: 7, date: '2026-12-01' }, { userId: 7, date: '2026-12-02' }]],
    [CrewReward, [{ userId: 7, date: '2026-12-02', reason: '크루 인증', amount: 20 }]],
    [PointUsage, [{ id: 1, userId: 7, date: '2026-12-03', reason: '시연용 적립', amount: 3000 }]],
    [Subscription, []],
    [Notification, []],
    [User, []], // 알림 설정. 없으면 켠 것으로 본다
  ]);
  const rows = (entity: unknown) =>
    (entity === Product ? products : entity === Order ? orders : (tables.get(entity) ?? [])) as never[];
  const m = {
    findBy: async (entity: unknown, where: Record<string, unknown>) => rows(entity).filter((p) => match(p, where)),
    find: async (entity: unknown, { where }: { where: Record<string, unknown> }) =>
      rows(entity).filter((p) => match(p, where)),
    insert: async (entity: unknown, row: Record<string, unknown> | Record<string, unknown>[]) => {
      tables.get(entity)!.push(...(Array.isArray(row) ? row : [row]));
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
    findOneBy: async (entity: unknown, where: Record<string, unknown>) =>
      rows(entity).find((p) => match(p, where)) ?? null,
    findOne: async (entity: unknown, { where }: { where: Record<string, unknown> }) =>
      entity === User ? { id: where.id } : (orders.find((o) => match(o as never, where)) ?? null),
    delete: async (_: unknown, where: Record<string, unknown>) => {
      cart = cart.filter((c) => !match(c, where));
    },
  };
  const dataSource = {
    manager: m,
    transaction: (cb: (mgr: typeof m) => unknown) => cb(m),
    getRepository: (entity: unknown) => ({ find: (opts: { where: Record<string, unknown> }) => m.find(entity, opts) }),
  };
  return {
    service: new OrdersService(dataSource as never),
    orders,
    cart: () => cart,
    usages: () => tables.get(PointUsage)!,
    subscriptions: tables.get(Subscription)!,
    notes: () => tables.get(Notification)! as { userId: number; title: string; body: string; link: string; createdAt?: Date }[],
    users: tables.get(User)!,
    manager: m,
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

describe('주문 상세 · 취소 (OrdersService)', () => {
  /** 포인트를 써서 결제한 주문. paidAt을 [ago]ms 전으로 옮긴다. */
  async function paidOrder(db: ReturnType<typeof fakeDb>, usePoints: number, ago = 0) {
    const order = await db.service.create(7, { items: [{ productId: 1, quantity: 1 }] });
    await db.service.pay(7, order.id, usePoints);
    const row = db.orders.find((o) => o.id === order.id)!;
    row.paidAt = new Date(Date.now() - ago);
    return row;
  }

  it('상세: 상품 사진·종류, 금액, 사용 포인트, 배송 단계 시각, 구독 주문 여부', async () => {
    const db = fakeDb();
    const order = await paidOrder(db, 3000);
    const detail = await db.service.findOne(7, order.id);
    expect(detail).toMatchObject({
      amount: 12900,
      pointsUsed: 3000,
      payAmount: 9900,
      fromSubscription: false,
      shippingAt: new Date(order.paidAt!.getTime() + 120_000),
      deliveredAt: new Date(order.paidAt!.getTime() + 180_000),
    });
    expect(detail.items[0]).toMatchObject({ productName: '그릭요거트', type: '간식', imageUrl: 'assets/p01.jpg' });
  });

  it('상세: 남의 주문이나 결제 전 주문은 404', async () => {
    const db = fakeDb();
    const order = await paidOrder(db, 0);
    await expect(db.service.findOne(8, order.id)).rejects.toThrow('주문을 찾을 수 없어요.');
    const ready = await db.service.create(7, { items: [{ productId: 1, quantity: 1 }] });
    await expect(db.service.findOne(7, ready.id)).rejects.toThrow('주문을 찾을 수 없어요.');
  });

  it('취소: CANCELED + canceledAt, 쓴 포인트를 "주문 취소 환급"으로 돌려준다', async () => {
    const db = fakeDb();
    const order = await paidOrder(db, 3000, 60_000);
    const canceled = await db.service.cancel(7, order.id);
    expect(canceled).toMatchObject({ status: 'CANCELED', pointsUsed: 3000 });
    expect(canceled.canceledAt).toBeInstanceOf(Date);
    expect(db.usages().at(-1)).toMatchObject({
      userId: 7,
      orderId: order.id,
      reason: '주문 취소 환급',
      amount: 3000,
    });
    // 사용 -3000 + 환급 +3000 → 시연용 적립 3000만 남는다
    expect(db.usages().reduce((sum, u) => sum + (u.amount as number), 0)).toBe(3000);
  });

  it('취소: 포인트를 안 쓴 주문은 환급 줄이 생기지 않는다', async () => {
    const db = fakeDb();
    const order = await paidOrder(db, 0);
    await db.service.cancel(7, order.id);
    expect(db.usages()).toHaveLength(1);
  });

  it('취소: 두 번 눌러도 한 번만 취소·환급된다', async () => {
    const db = fakeDb();
    const order = await paidOrder(db, 500);
    await db.service.cancel(7, order.id);
    await expect(db.service.cancel(7, order.id)).rejects.toThrow('이미 취소된 주문이에요.');
    expect(db.usages().filter((u) => u.reason === '주문 취소 환급')).toHaveLength(1);
  });

  it('취소: 결제 1분 59초 뒤에는 된다(DB 조건도 2분 기준)', async () => {
    const db = fakeDb();
    const order = await paidOrder(db, 500, 119_000);
    expect(await db.service.cancel(7, order.id)).toMatchObject({ status: 'CANCELED' });
  });

  it('취소: 배송이 시작된 주문(결제 2분 뒤)은 409, 그대로 PAID', async () => {
    const db = fakeDb();
    const order = await paidOrder(db, 500, 120_000);
    await expect(db.service.cancel(7, order.id)).rejects.toThrow('배송이 시작돼서 취소할 수 없어요.');
    expect(order.status).toBe('PAID');
    expect(db.usages()).toHaveLength(2);
  });

  it('취소: 남의 주문·결제 전 주문은 404, 구독 첫 회 주문은 409', async () => {
    const db = fakeDb();
    const order = await paidOrder(db, 0);
    await expect(db.service.cancel(8, order.id)).rejects.toThrow('주문을 찾을 수 없어요.');
    const ready = await db.service.create(7, { items: [{ productId: 1, quantity: 1 }] });
    await expect(db.service.cancel(7, ready.id)).rejects.toThrow('주문을 찾을 수 없어요.');

    db.subscriptions.push({ userId: 7, firstOrderId: order.id });
    expect((await db.service.findOne(7, order.id)).fromSubscription).toBe(true);
    await expect(db.service.cancel(7, order.id)).rejects.toThrow('구독 주문은 구독 해지로 관리해요.');
    expect(order.status).toBe('PAID');
  });
});

describe('주문·배송 알림 (order-notify)', () => {
  const name = { orderName: '그릭요거트 외 1건' };
  const MIN = 60_000;

  it('제목과 본문: 취소는 쓴 포인트가 있을 때만 환급 포인트를 붙인다', () => {
    expect(orderNote('paid', name)).toEqual({ title: '주문이 완료됐어요', body: '그릭요거트 외 1건' });
    expect(orderNote('shipping', name).title).toBe('배송이 시작됐어요');
    expect(orderNote('delivered', name).title).toBe('배송이 완료됐어요');
    expect(orderNote('canceled', { ...name, pointsUsed: 1200 })).toEqual({
      title: '주문이 취소됐어요',
      body: '그릭요거트 외 1건 · 1,200P 환급',
    });
    expect(orderNote('canceled', { ...name, pointsUsed: 0 }).body).toBe('그릭요거트 외 1건');
  });

  it('배송 단계: 2분 전에는 없음, 2분에 배송 시작, 3분에 배송 완료(이미 만든 단계는 빼고)', () => {
    const paidAt = new Date('2026-12-08T03:00:00Z');
    const at = (ms: number) => new Date(paidAt.getTime() + ms);
    const order = { status: 'PAID', paidAt, notifiedStage: 1 };
    expect(dueDeliveryNotes(order, at(2 * MIN - 1))).toEqual([]);
    expect(dueDeliveryNotes(order, at(2 * MIN))).toEqual([{ stage: 2, event: 'shipping', at: at(2 * MIN) }]);
    expect(dueDeliveryNotes(order, at(3 * MIN)).map((n) => n.event)).toEqual(['shipping', 'delivered']);
    expect(dueDeliveryNotes({ ...order, notifiedStage: 2 }, at(3 * MIN)).map((n) => n.event)).toEqual(['delivered']);
    expect(dueDeliveryNotes({ ...order, notifiedStage: 3 }, at(9 * MIN))).toEqual([]);
    // 알림 기능 전에 결제한 주문(0)과 취소된 주문은 만들지 않는다
    expect(dueDeliveryNotes({ ...order, notifiedStage: 0 }, at(9 * MIN))).toEqual([]);
    expect(dueDeliveryNotes({ ...order, status: 'CANCELED' }, at(9 * MIN))).toEqual([]);
  });

  async function paid(db: ReturnType<typeof fakeDb>, usePoints = 0) {
    const order = await db.service.create(7, { items: [{ productId: 1, quantity: 1 }, { productId: 4, quantity: 1 }] });
    await db.service.pay(7, order.id, usePoints);
    return db.orders.find((o) => o.id === order.id)!;
  }

  it('결제하면 "주문이 완료됐어요" 알림 하나와 notifiedStage 1, 누르면 주문 상세(order/<id>)', async () => {
    const db = fakeDb();
    const order = await paid(db);
    expect(order.notifiedStage).toBe(1);
    expect(db.notes()).toEqual([
      { userId: 7, title: '주문이 완료됐어요', body: '그릭요거트 외 1건', link: `order/${order.id}` },
    ]);
  });

  it('열 때 지난 단계 알림을 실제 단계 시각으로 만들고, 여러 번 열어도 한 번만 생긴다', async () => {
    const db = fakeDb();
    const order = await paid(db);
    const paidAt = order.paidAt!;
    await catchUpDelivery(db.manager as never, 7, new Date(paidAt.getTime() + 2 * MIN));
    await catchUpDelivery(db.manager as never, 7, new Date(paidAt.getTime() + 2 * MIN + 1));
    expect(db.notes().map((n) => n.title)).toEqual(['주문이 완료됐어요', '배송이 시작됐어요']);
    expect(db.notes()[1].createdAt).toEqual(new Date(paidAt.getTime() + 2 * MIN));
    expect(order.notifiedStage).toBe(2);

    await catchUpDelivery(db.manager as never, 7, new Date(paidAt.getTime() + 5 * MIN));
    await catchUpDelivery(db.manager as never, 7, new Date(paidAt.getTime() + 9 * MIN));
    expect(db.notes().map((n) => n.title)).toEqual(['주문이 완료됐어요', '배송이 시작됐어요', '배송이 완료됐어요']);
    expect(order.notifiedStage).toBe(3);
  });

  it('3분 넘게 지나서 처음 열면 배송 시작·완료 두 알림을 시각 순으로 만든다 (주문 내역·상세를 열 때도)', async () => {
    const db = fakeDb();
    const order = await paid(db);
    order.paidAt = new Date(Date.now() - 10 * MIN);
    await db.service.list(7);
    await db.service.findOne(7, order.id);
    expect(db.notes().map((n) => n.title)).toEqual(['주문이 완료됐어요', '배송이 시작됐어요', '배송이 완료됐어요']);
    expect(db.notes()[2].createdAt).toEqual(new Date(order.paidAt.getTime() + 3 * MIN));
  });

  it('다른 요청이 먼저 단계를 올렸으면(조건 불일치) 알림을 만들지 않는다', async () => {
    const db = fakeDb();
    const order = await paid(db);
    const stale = { ...order }; // 읽은 뒤 다른 요청이 3으로 올린 상황
    order.notifiedStage = 3;
    const m = { ...db.manager, find: async () => [stale] };
    await catchUpDelivery(m as never, 7, new Date(order.paidAt!.getTime() + 9 * MIN));
    expect(db.notes()).toHaveLength(1);
  });

  it('배송 알림을 끄면 만들지 않지만 단계는 올려서, 다시 켜도 지난 알림이 몰려 생기지 않는다', async () => {
    const db = fakeDb();
    db.users.push({ id: 7, alertShop: false });
    const order = await paid(db, 500);
    await catchUpDelivery(db.manager as never, 7, new Date(order.paidAt!.getTime() + 9 * MIN));
    expect(db.notes()).toEqual([]);
    expect(order.notifiedStage).toBe(3);
    db.users[0].alertShop = true;
    await catchUpDelivery(db.manager as never, 7, new Date(order.paidAt!.getTime() + 10 * MIN));
    expect(db.notes()).toEqual([]);
  });

  it('알림 기능 전에 결제한 주문(notifiedStage 0)은 배송 알림을 만들지 않는다', async () => {
    const db = fakeDb();
    const order = await paid(db);
    order.notifiedStage = 0;
    db.notes().length = 0;
    await catchUpDelivery(db.manager as never, 7, new Date(order.paidAt!.getTime() + 9 * MIN));
    expect(db.notes()).toEqual([]);
    expect(order.notifiedStage).toBe(0);
  });

  it('취소하면 "주문이 취소됐어요" + 환급 포인트, 취소된 주문은 배송 알림이 생기지 않는다', async () => {
    const db = fakeDb();
    const order = await paid(db, 1200);
    await db.service.cancel(7, order.id);
    expect(db.notes().at(-1)).toEqual({
      userId: 7,
      title: '주문이 취소됐어요',
      body: '그릭요거트 외 1건 · 1,200P 환급',
      link: `order/${order.id}`,
    });
    await catchUpDelivery(db.manager as never, 7, new Date(order.paidAt!.getTime() + 9 * MIN));
    expect(db.notes().map((n) => n.title)).toEqual(['주문이 완료됐어요', '주문이 취소됐어요']);
  });

  it('남의 주문 단계는 건드리지 않는다', async () => {
    const db = fakeDb();
    const order = await paid(db);
    await catchUpDelivery(db.manager as never, 8, new Date(order.paidAt!.getTime() + 9 * MIN));
    expect(order.notifiedStage).toBe(1);
    expect(db.notes()).toHaveLength(1);
  });
});
