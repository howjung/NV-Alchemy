// 주문·배송 알림. 팀 알림(notification 테이블)에 link 'order/<주문 id>'로 넣는다.
// 배송 단계는 저장하지 않고 결제 시각으로 계산하므로, 지난 단계 알림은 "열 때"(알림 목록·주문 내역·주문 상세) 만든다.
// Render 무료 서버는 잠들 수 있어 타이머(cron)보다 이 방식이 늘 정확하다(푸시가 없어 알림은 열어야 보인다).
import { EntityManager, In } from 'typeorm';
import { Notification } from '../notifications/entities/notification.entity';
import { User } from '../users/entities/user.entity';
import { Order } from './entities/order.entity';
import { deliveryTimes } from './order-rules';

export const ORDER_LINK_PREFIX = 'order/';

/**
 * order.notifiedStage: 어디까지 알림을 만들었는지. 같은 알림이 두 번 생기지 않게 조건을 걸고 올린다.
 * 0은 이 기능 전에 결제한 주문이라 배송 알림을 만들지 않는다(예전 주문 알림이 한꺼번에 생기지 않게).
 */
export const STAGE = { NONE: 0, PAID: 1, SHIPPING: 2, DELIVERED: 3 } as const;

type OrderLike = { orderName: string; pointsUsed?: number };
export type OrderEvent = 'paid' | 'shipping' | 'delivered' | 'canceled';

/** 알림 제목과 본문. 취소는 쓴 포인트가 있으면 환급 포인트를 붙인다. */
export function orderNote(event: OrderEvent, order: OrderLike) {
  const title = {
    paid: '주문이 완료됐어요',
    shipping: '배송이 시작됐어요',
    delivered: '배송이 완료됐어요',
    canceled: '주문이 취소됐어요',
  }[event];
  const points = order.pointsUsed ?? 0;
  const body =
    event === 'canceled' && points > 0
      ? `${order.orderName} · ${points.toLocaleString('en-US')}P 환급`
      : order.orderName;
  return { title, body };
}

/**
 * 지금 만들어야 할 배송 알림(단계와 그 단계가 된 시각). 결제된(PAID) 주문이고,
 * 결제 알림을 만든 뒤(notifiedStage ≥ 1)이며, 그 단계 시각이 지난 것만.
 */
export function dueDeliveryNotes(
  order: { status: string; paidAt: Date | null; notifiedStage: number },
  now: Date,
): { stage: number; event: OrderEvent; at: Date }[] {
  if (order.status !== 'PAID' || order.notifiedStage < STAGE.PAID) return [];
  const { shippingAt, deliveredAt } = deliveryTimes(order.paidAt);
  if (!shippingAt || !deliveredAt) return [];
  return [
    { stage: STAGE.SHIPPING, event: 'shipping' as const, at: shippingAt },
    { stage: STAGE.DELIVERED, event: 'delivered' as const, at: deliveredAt },
  ].filter((n) => n.stage > order.notifiedStage && now >= n.at);
}

/** 쇼핑 알림을 켰는지(프로필 · 알림 설정의 "배송"). 끄면 알림을 만들지 않는다. */
async function shopAlertOn(m: EntityManager, userId: number) {
  const user = await m.findOneBy(User, { id: userId });
  return user?.alertShop !== false;
}

async function addNotes(
  m: EntityManager,
  userId: number,
  orderId: number,
  notes: { title: string; body: string; createdAt?: Date }[],
) {
  if (!notes.length) return;
  await m.insert(
    Notification,
    notes.map((n) => ({ ...n, userId, link: `${ORDER_LINK_PREFIX}${orderId}` })),
  );
}

/** 결제 완료 알림. 결제와 같은 트랜잭션에서 부른다(notifiedStage는 결제할 때 1로 바꾼다). */
export async function notifyPaid(m: EntityManager, userId: number, order: OrderLike & { id: number }) {
  if (await shopAlertOn(m, userId)) await addNotes(m, userId, order.id, [orderNote('paid', order)]);
}

/** 주문 취소 알림. 취소와 같은 트랜잭션에서 부른다. */
export async function notifyCanceled(m: EntityManager, userId: number, order: OrderLike & { id: number }) {
  if (await shopAlertOn(m, userId)) await addNotes(m, userId, order.id, [orderNote('canceled', order)]);
}

/**
 * 시각이 지난 배송 단계 알림을 만든다. 알림의 시각은 실제 단계 시각(결제 2분·3분 뒤)이다.
 * notifiedStage를 "읽은 값일 때만" 올리고, 올린 경우에만 알림을 만들어서 동시에 불러도 한 번만 생긴다.
 * 알림을 꺼 둔 사람은 단계만 올리고 알림은 만들지 않는다(다시 켜도 지난 알림이 몰려 생기지 않게).
 */
export async function catchUpDelivery(m: EntityManager, userId: number, now = new Date()) {
  const orders = await m.find(Order, {
    where: { userId, status: 'PAID', notifiedStage: In([STAGE.PAID, STAGE.SHIPPING]) },
  });
  let on: boolean | null = null;
  for (const order of orders) {
    const due = dueDeliveryNotes(order, now);
    if (!due.length) continue;
    const result = await m.update(
      Order,
      { id: order.id, userId, notifiedStage: order.notifiedStage },
      { notifiedStage: due[due.length - 1].stage },
    );
    if (!result.affected) continue; // 다른 요청이 먼저 만들었다
    on ??= await shopAlertOn(m, userId);
    if (on) {
      await addNotes(
        m,
        userId,
        order.id,
        due.map((n) => ({ ...orderNote(n.event, order), createdAt: n.at })),
      );
    }
  }
}
