import 'reflect-metadata';
import { Inquiry } from '../inquiries/entities/inquiry.entity';
import { CartItem } from '../cart/entities/cart-item.entity';
import { Meal } from '../meals/entities/meal.entity';
import { OrderItem } from '../orders/entities/order-item.entity';
import { Order } from '../orders/entities/order.entity';
import { RecordDay } from '../streak/entities/record-day.entity';
import { Subscription } from '../subscriptions/entities/subscription.entity';
import { Weight } from '../weights/entities/weight.entity';
import { User } from './entities/user.entity';
import { UsersService } from './users.service';
import { Notification } from '../notifications/entities/notification.entity';

describe('회원 탈퇴', () => {
  it('장바구니·구독·주문 상품·주문도 같은 트랜잭션에서 지운다', async () => {
    const deleted: { entity: string; where: unknown }[] = [];
    const m = {
      findOneBy: async () => ({ id: 7, crewId: null }),
      find: async () => [{ id: 11 }, { id: 12 }],
      delete: async (entity: { name: string }, where: unknown) => {
        deleted.push({ entity: entity.name, where });
      },
    };
    const dataSource = { transaction: (cb: (mgr: typeof m) => unknown) => cb(m) };
    const service = new UsersService({} as never, dataSource as never);

    await expect(service.remove(7)).resolves.toEqual({ deleted: true });
    const names = deleted.map((d) => d.entity);
    for (const e of [Inquiry, CartItem, Subscription, OrderItem, Order, Weight, Meal, RecordDay, User]) {
      expect(names).toContain(e.name);
    }
    // 주문 상품은 주문보다 먼저, 계정은 마지막에
    expect(names.indexOf(OrderItem.name)).toBeLessThan(names.indexOf(Order.name));
    expect(names.at(-1)).toBe(User.name);
    const items = deleted.find((d) => d.entity === OrderItem.name)!.where as {
      orderRowId: { _value: number[] };
    };
    expect(items.orderRowId._value).toEqual([11, 12]);
    expect(deleted.find((d) => d.entity === CartItem.name)!.where).toEqual({ userId: 7 });
    // 주문·배송 알림(link 'order/…')도 같은 notification 테이블이라 종류 조건 없이 내 알림 전체를 지운다
    expect(deleted.find((d) => d.entity === Notification.name)!.where).toEqual({ userId: 7 });
  });
});
