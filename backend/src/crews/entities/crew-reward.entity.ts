import { Column, Entity, Index, PrimaryGeneratedColumn, Unique } from 'typeorm';

// 크루 리워드 적립 내역(약관 제9조). 같은 사람·같은 날·같은 사유는 한 번만 받는다.
@Entity()
@Unique(['userId', 'date', 'reason'])
export class CrewReward {
  @PrimaryGeneratedColumn()
  id: number;

  @Index()
  @Column()
  userId: number;

  @Column()
  crewId: number;

  @Column()
  date: string; // 'YYYY-MM-DD' (한국 시간)

  @Column()
  reason: string; // '크루 인증' | '전원 인증' | '7일 연속 인증'

  @Column()
  amount: number;
}
