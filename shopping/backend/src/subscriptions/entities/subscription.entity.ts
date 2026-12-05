import { Column, CreateDateColumn, Entity, Index, PrimaryGeneratedColumn } from 'typeorm';

export const CYCLES = ['1주', '2주', '4주'] as const;
export type Cycle = (typeof CYCLES)[number];
export type SubscriptionStatus = 'ACTIVE' | 'CANCELED';

// 데모 정기 구독. 첫 회만 모의 결제하고, 이후 자동 결제는 일어나지 않는다(다음 결제일도 두지 않는다).
@Entity()
export class Subscription {
  @PrimaryGeneratedColumn()
  id: number;

  @Index()
  @Column()
  userId: number;

  @Column()
  productId: number;

  @Column()
  productName: string; // 구독 당시 이름

  @Column({ type: 'int' })
  price: number; // 구독 당시 1개 가격 (서버의 product.price)

  @Column({ type: 'int' })
  quantity: number;

  @Column({ type: 'varchar' })
  cycle: Cycle;

  @Column({ type: 'varchar', default: 'ACTIVE' })
  status: SubscriptionStatus;

  @Column()
  firstOrderId: number; // 첫 회 모의 결제 주문(order.id)

  @CreateDateColumn()
  createdAt: Date;

  @Column({ type: 'timestamptz', nullable: true })
  canceledAt: Date | null;
}
