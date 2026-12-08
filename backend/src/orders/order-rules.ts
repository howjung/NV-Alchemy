// 주문 금액·이름 계산. DB 없이 테스트할 수 있게 따로 둔다.

export const ORDER_NAME_MAX = 100;

export type PricedLine = { price: number; quantity: number };

/** 주문 금액 = 서버의 product.price × 수량 합계. 앱이 보낸 금액은 쓰지 않는다. */
export function orderAmount(lines: PricedLine[]): number {
  return lines.reduce((sum, l) => sum + l.price * l.quantity, 0);
}

/** '닭가슴살 1kg' / '닭가슴살 1kg 외 2건' (100자 이내). */
export function orderName(names: string[]): string {
  const rest = names.length > 1 ? ` 외 ${names.length - 1}건` : '';
  const room = ORDER_NAME_MAX - rest.length;
  const first = names[0] ?? '상품';
  return (first.length > room ? `${first.slice(0, room - 1)}…` : first) + rest;
}

/**
 * 쓸 포인트 확인(1P = 1원, 최소 사용 금액 없음). 괜찮으면 null, 아니면 400으로 보낼 안내 문구.
 * 보유 포인트와 결제할 상품 금액을 넘을 수 없다.
 */
export function checkUsePoints(
  usePoints: number,
  balance: number,
  amount: number,
): string | null {
  if (!Number.isInteger(usePoints) || usePoints < 0)
    return '사용할 포인트를 확인해 주세요.';
  if (usePoints > balance) return '보유 포인트보다 많이 쓸 수 없어요.';
  if (usePoints > amount) return '결제 금액보다 많이 쓸 수 없어요.';
  return null;
}

/** 응답에 최종 결제 금액(상품 금액 − 사용 포인트)을 붙인다. */
export function withPayAmount<
  T extends { amount: number; pointsUsed?: number },
>(order: T) {
  const pointsUsed = order.pointsUsed ?? 0;
  return { ...order, pointsUsed, payAmount: order.amount - pointsUsed };
}

// ---- 모의 배송 단계 (작업 4) ----
// 저장하지 않고 결제 시각(paidAt)으로 계산한다. 시연하기 좋게 짧게 둔다.
// 주문 완료 → (결제 2분 뒤) 배송 중 → (결제 3분 뒤) 배송 완료. 취소는 배송 중 전(결제 2분 미만)까지만.
export const SHIPPING_AFTER_MIN = 2;
export const DELIVERED_AFTER_MIN = 3;
const MINUTE_MS = 60_000;

/** 배송 중·배송 완료가 되는 시각. 결제 전이면 null. */
export function deliveryTimes(paidAt: Date | null) {
  if (!paidAt) return { shippingAt: null, deliveredAt: null };
  const paid = new Date(paidAt).getTime();
  return {
    shippingAt: new Date(paid + SHIPPING_AFTER_MIN * MINUTE_MS),
    deliveredAt: new Date(paid + DELIVERED_AFTER_MIN * MINUTE_MS),
  };
}

/** 배송이 시작되는 기준: 이 시각보다 뒤에 결제한 주문만 취소할 수 있다. */
export function cancelDeadlinePaidAfter(now: Date): Date {
  return new Date(now.getTime() - SHIPPING_AFTER_MIN * MINUTE_MS);
}

/** 취소할 수 없는 이유(409로 보낼 안내 문구). 취소할 수 있으면 null. */
export function cancelProblem(
  order: { status: string; paidAt: Date | null },
  now: Date,
): string | null {
  if (order.status === 'CANCELED') return '이미 취소된 주문이에요.';
  if (order.status !== 'PAID' || !order.paidAt)
    return '결제된 주문만 취소할 수 있어요.';
  if (now >= deliveryTimes(order.paidAt).shippingAt!) {
    return '배송이 시작돼서 취소할 수 없어요.';
  }
  return null;
}

/** 응답용 주문: 최종 결제 금액과 배송 단계 시각을 붙인다. */
export function toOrderView<
  T extends { amount: number; pointsUsed?: number; paidAt: Date | null },
>(order: T) {
  return { ...withPayAmount(order), ...deliveryTimes(order.paidAt) };
}
