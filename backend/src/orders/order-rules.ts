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
