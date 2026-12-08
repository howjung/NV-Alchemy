import {
  Column,
  CreateDateColumn,
  Entity,
  Index,
  PrimaryGeneratedColumn,
} from 'typeorm';

// 식단 기록·크루 리워드 말고 포인트가 바뀐 내역. 사용은 음수, 환급·시연용 적립은 양수.
// 예: -1500 '주문 결제 사용' / +1500 '주문 취소 환급'(작업 4) / +3000 '시연용 적립'(npm run points:grant)
@Entity()
export class PointUsage {
  @PrimaryGeneratedColumn()
  id: number;

  @Index()
  @Column()
  userId: number;

  // 주문과 관련된 줄이면 order.id, 아니면 null(시연용 적립)
  @Column({ type: 'int', nullable: true })
  orderId: number | null;

  @Column()
  date: string; // 'YYYY-MM-DD' (한국 시간)

  @Column()
  reason: string;

  @Column({ type: 'int' })
  amount: number;

  @CreateDateColumn()
  createdAt: Date;
}
