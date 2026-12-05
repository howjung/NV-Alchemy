import { Column, CreateDateColumn, Entity, Index, PrimaryGeneratedColumn } from 'typeorm';

@Entity()
export class Post {
  @PrimaryGeneratedColumn()
  id: number;

  @Index()
  @Column()
  userId: number;

  @Column('text')
  caption: string;

  @Column()
  meal: string; // '아침' | '점심' | '저녁' | '간식'

  @Column()
  visibility: string; // '공개' | '비공개' | '크루만 공개'

  @Column({ default: false })
  crew: boolean; // 크루 식단 인증으로 올렸는지(크루 서버가 생기기 전까지는 표시만)

  @CreateDateColumn()
  createdAt: Date;
}
