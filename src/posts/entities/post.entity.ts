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
  crew: boolean; // 크루 식단 인증으로 올렸는지

  // 글을 올릴 때 속해 있던 크루. "크루만 공개" 글은 이 크루의 가입 멤버에게 보인다.
  // 크루를 떠나거나 크루가 사라지면 null
  @Index()
  @Column({ type: 'int', nullable: true })
  crewId: number | null;

  // 사진은 앱이 작게 줄여 올린다(긴 변 1280px, 약 200KB). shortcut: 파일 저장소가 없어 DB에 두고, 늘어나면 Supabase Storage로 옮긴다
  @Column({ type: 'bytea', nullable: true, select: false })
  photo: Buffer | null;

  @Column({ default: false })
  hasPhoto: boolean; // 피드를 받을 때 사진 바이트까지 읽지 않으려고 따로 둔다

  @CreateDateColumn()
  createdAt: Date;
}
