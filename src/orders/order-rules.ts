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
