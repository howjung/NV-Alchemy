import { Column, CreateDateColumn, Entity, Index, PrimaryGeneratedColumn } from 'typeorm';

@Entity()
export class Notification {
  @PrimaryGeneratedColumn()
  id: number;

  @Index()
  @Column()
  userId: number; // 내 알림만 보여 주기 위한 주인

  @Column()
  title: string;

  @Column('text')
  body: string;

  @Column({ default: false })
  isRead: boolean;

  // 알림을 누르면 갈 곳: 'crew/applicants' | 'crew' | 'crew/explore' | 'post/<id>'. 없으면 이동하지 않는다
  @Column({ type: 'varchar', nullable: true })
  link: string | null;

  @CreateDateColumn()
  createdAt: Date;
}
