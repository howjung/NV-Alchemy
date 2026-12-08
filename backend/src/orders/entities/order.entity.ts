import {
  Column,
  CreateDateColumn,
  Entity,
  Index,
  OneToMany,
  PrimaryGeneratedColumn,
} from 'typeorm';
import { OrderItem } from './order-item.entity';

// READY: 주문만 만들고 결제 전 / PAID: 모의 결제 완료 / CANCELED: 취소(POST /orders/:id/cancel, 배송 중 전까지만)
export type OrderStatus = 'READY' | 'PAID' | 'CANCELED';

// 앱 안 모의 결제 주문(실제 결제·배송 없음). 상품은 order_item에 여러 개 담긴다.
@Entity()
export class Order {
  @PrimaryGeneratedColumn()
  id: number;

  @Index()
  @Column()
  userId: number;

  @Column()
  orderName: string; // 예: '닭가슴살 1kg 외 2건' (100자 이내)

  @Column({ type: 'int' })
  amount: number; // 서버의 product.price × 수량 합계로만 정한다

  // 결제할 때 쓴 포인트(1P = 1원). 최종 결제 금액 = amount - pointsUsed
  @Column({ type: 'int', default: 0 })
  pointsUsed: number;

  // 장바구니에서 주문했으면 결제 뒤 장바구니에서 뺀다
  @Column({ default: false })
  fromCart: boolean;

  @Column({ type: 'varchar', default: 'READY' })
  status: OrderStatus;

  @OneToMany(() => OrderItem, (item) => item.order, { cascade: ['insert'] })
  items: OrderItem[];

  @CreateDateColumn()
  createdAt: Date;

  @Column({ type: 'timestamptz', nullable: true })
  paidAt: Date | null;

  @Column({ type: 'timestamptz', nullable: true })
  canceledAt: Date | null;

  // 주문·배송 알림을 어디까지 만들었는지 (order-notify.ts의 STAGE). 0: 알림 기능 전 주문
  @Column({ type: 'int', default: 0 })
  notifiedStage: number;
}
