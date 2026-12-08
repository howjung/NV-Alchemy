import { Entity, PrimaryGeneratedColumn, Column, CreateDateColumn, Index } from 'typeorm';

@Entity()
export class User {
  @PrimaryGeneratedColumn()
  id: number;

  @Column({ unique: true })
  email: string;

  // select: false → 평소 조회 결과에 섞여 나가지 않는다(로그인 때만 명시해서 읽음)
  @Column({ select: false })
  passwordHash: string;

  @Column()
  nickname: string;

  // 발표자료의 User.crew_id·role. 가입 신청 중(대기)인 크루는 crew_application에 따로 둔다
  @Index()
  @Column({ type: 'int', nullable: true })
  crewId: number | null;

  @Column({ default: 'MEMBER' })
  role: string; // 'LEADER' | 'MEMBER' (crewId가 있을 때만 의미가 있다)

  // 아래 신체 정보는 가입 직후엔 비어 있고, 온보딩에서 PATCH /users/me로 채운다
  @Column({ type: 'varchar', nullable: true })
  gender: string | null; // '남' | '여'

  @Column({ type: 'varchar', nullable: true })
  phone: string | null; // '010-1234-5678' (가입할 때 받는다. 기존 회원은 null)

  @Column({ type: 'varchar', nullable: true })
  birthDate: string | null; // 'YYYY-MM-DD'

  @Column({ type: 'float', nullable: true })
  heightCm: number | null;

  @Column({ type: 'float', nullable: true })
  targetWeight: number | null;

  // 앱이 키·체중·활동량으로 권장값을 계산한다. 사용자가 저장하기 전에는 null
  @Column({ type: 'int', nullable: true })
  dailyCalorieGoal: number | null;

  // 프로필 사진. 게시물 사진처럼 임시로 DB에 둔다(평소 조회에는 섞지 않는다)
  // shortcut: DB 용량을 쓴다. 사용자가 늘면 파일 저장소로 옮기고 경로만 둔다
  @Column({ type: 'bytea', nullable: true, select: false })
  photo: Buffer | null;

  @Column({ default: false })
  hasPhoto: boolean;

  // 알림 설정(프로필 · 알림 설정). 끄면 그 종류의 알림이 알림함에 보이지 않는다
  @Column({ default: true })
  alertMeal: boolean; // 식단 기록(포인트·연속 기록)

  @Column({ default: true })
  alertCrew: boolean; // 크루 활동(가입·인증·반응)

  @Column({ default: true })
  alertShop: boolean; // 배송(주문·배송 상태)

  // 비밀번호 찾기: 메일로 보낸 6자리 코드의 해시와 만료 시각, 틀린 횟수. 평소 조회에는 섞지 않는다
  @Column({ type: 'varchar', nullable: true, select: false })
  resetCodeHash: string | null;

  @Column({ type: 'timestamp', nullable: true, select: false })
  resetExpiresAt: Date | null;

  @Column({ default: 0, select: false })
  resetTries: number;

  @CreateDateColumn()
  createdAt: Date;
}
