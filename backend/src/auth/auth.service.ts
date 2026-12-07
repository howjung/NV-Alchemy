import {
  BadRequestException,
  ConflictException,
  Injectable,
  Logger,
  ServiceUnavailableException,
  UnauthorizedException,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { randomInt } from 'node:crypto';
import { JwtService } from '@nestjs/jwt';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { User } from '../users/entities/user.entity';
import { LoginDto } from './dto/login.dto';
import { SignupDto } from './dto/signup.dto';
import { ResetConfirmDto } from './dto/password-reset.dto';
import { sendResetCode } from './mail';
import { hashPassword, verifyPassword } from './password';

const CODE_MINUTES = 10; // 코드 유효 시간
const RESEND_SECONDS = 60; // 같은 이메일로 다시 보내기 최소 간격
const MAX_TRIES = 5; // 코드를 이만큼 틀리면 새 코드를 받아야 한다

@Injectable()
export class AuthService {
  constructor(
    @InjectRepository(User) private users: Repository<User>,
    private jwt: JwtService,
    private config: ConfigService,
  ) {}

  private logger = new Logger(AuthService.name);

  async signup(dto: SignupDto) {
    const email = dto.email.toLowerCase();
    if (await this.users.existsBy({ email })) {
      throw new ConflictException('이미 가입된 이메일이에요.');
    }
    const user = await this.users.save(
      this.users.create({
        email,
        nickname: dto.nickname,
        passwordHash: await hashPassword(dto.password),
      }),
    );
    return this.issueToken(user);
  }

  async login(dto: LoginDto) {
    // passwordHash는 평소 조회에서 빠져 있어서(select: false) 로그인 때만 명시해서 가져온다
    const user = await this.users.findOne({
      where: { email: dto.email.toLowerCase() },
      select: { id: true, email: true, nickname: true, passwordHash: true },
    });
    // 이메일이 없든 비밀번호가 틀리든 같은 메시지: 가입 여부를 알아내지 못하게 한다
    if (!user || !(await verifyPassword(dto.password, user.passwordHash))) {
      throw new UnauthorizedException('이메일 또는 비밀번호가 올바르지 않아요.');
    }
    return this.issueToken(user);
  }

  /** 비밀번호 찾기 1단계: 가입한 이메일이면 6자리 코드를 메일로 보낸다. 가입 여부는 응답으로 알려 주지 않는다. */
  async requestReset(rawEmail: string) {
    const email = rawEmail.toLowerCase();
    const user = await this.users.findOne({
      where: { email },
      select: { id: true, resetExpiresAt: true },
    });
    if (!user) return { ok: true };
    // 방금 보냈으면 다시 만들지 않는다(메일 폭탄·코드 바꿔치기 방지)
    const sentAt = user.resetExpiresAt && user.resetExpiresAt.getTime() - CODE_MINUTES * 60_000;
    if (sentAt && Date.now() - sentAt < RESEND_SECONDS * 1000) return { ok: true };

    const code = String(randomInt(0, 1_000_000)).padStart(6, '0');
    await this.users.update(user.id, {
      resetCodeHash: await hashPassword(code),
      resetExpiresAt: new Date(Date.now() + CODE_MINUTES * 60_000),
      resetTries: 0,
    });
    const key = this.config.get<string>('RESEND_API_KEY');
    if (!key) {
      // shortcut: 메일 키가 없는 로컬 개발에서는 서버 로그로 코드를 확인한다
      this.logger.warn(`RESEND_API_KEY 없음. ${email} 재설정 코드: ${code}`);
      return { ok: true };
    }
    const from = this.config.get<string>('MAIL_FROM') ?? 'Antifreeze <onboarding@resend.dev>';
    if (!(await sendResetCode(key, from, email, code))) {
      throw new ServiceUnavailableException('메일을 보내지 못했어요. 잠시 후 다시 시도해 주세요.');
    }
    return { ok: true };
  }

  /** 비밀번호 찾기 2단계: 코드가 맞으면 새 비밀번호로 바꾸고 코드를 지운다. */
  async confirmReset(dto: ResetConfirmDto) {
    const user = await this.users.findOne({
      where: { email: dto.email.toLowerCase() },
      select: { id: true, resetCodeHash: true, resetExpiresAt: true, resetTries: true },
    });
    const wrong = new BadRequestException('코드가 맞지 않거나 만료됐어요. 코드를 다시 받아 주세요.');
    if (
      !user?.resetCodeHash ||
      !user.resetExpiresAt ||
      user.resetExpiresAt.getTime() < Date.now() ||
      user.resetTries >= MAX_TRIES
    ) {
      throw wrong;
    }
    if (!(await verifyPassword(dto.code, user.resetCodeHash))) {
      await this.users.update(user.id, { resetTries: user.resetTries + 1 });
      throw wrong;
    }
    await this.users.update(user.id, {
      passwordHash: await hashPassword(dto.newPassword),
      resetCodeHash: null,
      resetExpiresAt: null,
      resetTries: 0,
    });
    return { ok: true };
  }

  // 토큰 안에는 유저 번호(sub)만 넣는다. 비밀번호 같은 값은 절대 넣지 않는다.
  private async issueToken(user: User) {
    return {
      accessToken: await this.jwt.signAsync({ sub: user.id }),
      user: { id: user.id, email: user.email, nickname: user.nickname },
    };
  }
}
