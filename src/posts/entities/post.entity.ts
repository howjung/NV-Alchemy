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

  // 사진은 앱이 작게 줄여 올린다(긴 변 1280px, 약 200KB). shortcut: 파일 저장소가 없어 DB에 두고, 늘어나면 Supabase Storage로 옮긴다
  @Column({ type: 'bytea', nullable: true, select: false })
  photo: Buffer | null;

  @Column({ default: false })
  hasPhoto: boolean; // 피드를 받을 때 사진 바이트까지 읽지 않으려고 따로 둔다

  @CreateDateColumn()
  createdAt: Date;
}
