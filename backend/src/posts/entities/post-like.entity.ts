import { Column, Entity, Index, PrimaryGeneratedColumn, Unique } from 'typeorm';

// 게시물당 사용자 1회. 같은 줄이 두 번 들어가지 못하게 DB가 막는다.
@Entity()
@Unique(['postId', 'userId'])
export class PostLike {
  @PrimaryGeneratedColumn()
  id: number;

  @Index()
  @Column()
  postId: number;

  @Column()
  userId: number;
}
