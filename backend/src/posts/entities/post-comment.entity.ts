import { Column, CreateDateColumn, Entity, Index, PrimaryGeneratedColumn } from 'typeorm';

@Entity()
export class PostComment {
  @PrimaryGeneratedColumn()
  id: number;

  @Index()
  @Column()
  postId: number;

  @Column()
  userId: number;

  @Column()
  author: string; // 쓸 때의 닉네임. shortcut: 닉네임을 바꿔도 예전 댓글은 그대로

  @Column('text')
  text: string;

  @CreateDateColumn()
  createdAt: Date;
}
