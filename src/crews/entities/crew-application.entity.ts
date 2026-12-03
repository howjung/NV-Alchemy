import { Column, CreateDateColumn, Entity, Index, PrimaryGeneratedColumn } from 'typeorm';

// 가입 신청(신청 대기). 수락하면 users.crewId로 옮기고 이 줄은 지운다.
// userId unique: 신청은 한 번에 한 크루에만 할 수 있다(PRD 미확정, 제안값)
@Entity()
export class CrewApplication {
  @PrimaryGeneratedColumn()
  id: number;

  @Index()
  @Column()
  crewId: number;

  @Column({ unique: true })
  userId: number;

  @CreateDateColumn()
  createdAt: Date;
}
