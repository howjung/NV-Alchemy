import { Column, CreateDateColumn, Entity, Index, PrimaryGeneratedColumn } from 'typeorm';

// 고객센터 1:1 문의. 지금은 접수만 저장한다(답변 방식은 확정 필요 N19)
@Entity()
export class Inquiry {
  @PrimaryGeneratedColumn()
  id: number;

  @Index()
  @Column()
  userId: number;

  @Column('text')
  content: string;

  @CreateDateColumn()
  createdAt: Date;
}
