import 'reflect-metadata';
import { plainToInstance } from 'class-transformer';
import { validateSync } from 'class-validator';
import { CreateSubscriptionDto } from './dto/create-subscription.dto';
import { SubscriptionsService } from './subscriptions.service';

type Sub = { id: number; userId: number; productId: number; status: string; canceledAt?: Date | null };

/** 트랜잭션·저장소·주문 서비스를 메모리로 흉내 낸다. */
function fake({ payFails = false } = {}) {
  const subs: Sub[] = [];
  const calls: string[] = [];
  const matches = (s: Sub, where: Partial<Sub>) =>
    Object.entries(where).every(([k, v]) => s[k as keyof Sub] === v);
  const m = {
    findOneBy: async (_: unknown, where: Partial<Sub>) => subs.find((s) => matches(s, where)) ?? null,
    create: (_: unknown, data: object) => ({ ...data }),
    save: async (data: Sub) => {
      const saved = { ...data, id: subs.length + 1 };
      subs.push(saved);
      return saved;
    },
  };
  const repo = {
    find: async ({ where }: { where: Partial<Sub> }) => subs.filter((s) => matches(s, where)),
    update: async (where: Partial<Sub>, set: Partial<Sub>) => {
      const rows = subs.filter((s) => matches(s, where));
      rows.forEach((s) => Object.assign(s, set));
      return { affected: rows.length };
    },
    findOneBy: async (where: Partial<Sub>) => subs.find((s) => matches(s, where)) ?? null,
  };
  const dataSource = {
    // 실제 트랜잭션처럼: 콜백이 실패하면 그 안에서 저장한 구독을 되돌린다
    transaction: async (cb: (mgr: typeof m) => Promise<unknown>) => {
      const before = subs.length;
      try {
        return await cb(m);
      } catch (e) {
        subs.length = before;
        throw e;
      }
    },
    getRepository: () => repo,
  };
  const orders = {
    createIn: async (_: unknown, userId: number, dto: { items: { productId: number; quantity: number }[] }) => {
      calls.push(`create ${dto.items[0].productId}×${dto.items[0].quantity}`);
      return { id: 50, userId };
    },
    payIn: async (_: unknown, userId: number, id: number) => {
      calls.push(`pay ${id}`);
      if (payFails) throw new Error('결제 실패');
      return { id, status: 'PAID', items: [{ productName: '그릭요거트', price: 12900 }] };
    },
  };
  return { service: new SubscriptionsService(dataSource as never, orders as never), subs, calls };
}

describe('데모 구독', () => {
  it('주기는 1주·2주·4주만, 수량은 1~99', () => {
    const errors = (body: object) => validateSync(plainToInstance(CreateSubscriptionDto, body)).length;
    expect(errors({ productId: 1, quantity: 1, cycle: '2주' })).toBe(0);
    expect(errors({ productId: 1, quantity: 1, cycle: '3주' })).toBeGreaterThan(0);
    expect(errors({ productId: 1, quantity: 0, cycle: '1주' })).toBeGreaterThan(0);
  });

  it('첫 회 주문을 만들고 모의 결제한 뒤 ACTIVE로 등록한다(이름·가격은 주문 당시 값)', async () => {
    const f = fake();
    const { subscription, order } = await f.service.create(7, { productId: 1, quantity: 2, cycle: '2주' });
    expect(f.calls).toEqual(['create 1×2', 'pay 50']);
    expect(order.status).toBe('PAID');
    expect(subscription).toMatchObject({
      userId: 7,
      productId: 1,
      productName: '그릭요거트',
      price: 12900,
      quantity: 2,
      cycle: '2주',
      status: 'ACTIVE',
      firstOrderId: 50,
    });
  });

  it('첫 회 결제가 실패하면 구독도 남지 않는다', async () => {
    const f = fake({ payFails: true });
    await expect(f.service.create(7, { productId: 1, quantity: 1, cycle: '1주' })).rejects.toThrow('결제 실패');
    expect(f.subs).toHaveLength(0);
  });

  it('같은 상품을 이미 구독 중이면 거절한다', async () => {
    const f = fake();
    await f.service.create(7, { productId: 1, quantity: 1, cycle: '1주' });
    await expect(f.service.create(7, { productId: 1, quantity: 1, cycle: '4주' })).rejects.toThrow(
      '이미 구독 중인 상품이에요.',
    );
  });

  it('해지: 내 ACTIVE 구독만 CANCELED, 두 번째는 409, 남의 구독은 404', async () => {
    const f = fake();
    const { subscription } = await f.service.create(7, { productId: 1, quantity: 1, cycle: '1주' });
    await expect(f.service.cancel(8, subscription.id)).rejects.toThrow('구독을 찾을 수 없어요.');
    const canceled = await f.service.cancel(7, subscription.id);
    expect(canceled.status).toBe('CANCELED');
    expect(canceled.canceledAt).toBeInstanceOf(Date);
    await expect(f.service.cancel(7, subscription.id)).rejects.toThrow('이미 해지된 구독이에요.');
    // 해지한 뒤에는 같은 상품을 다시 구독할 수 있다
    await expect(f.service.create(7, { productId: 1, quantity: 1, cycle: '1주' })).resolves.toBeTruthy();
  });
});
