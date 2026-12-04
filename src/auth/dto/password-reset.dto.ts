import { IsEmail, IsString, Matches, MinLength } from 'class-validator';

export class ResetRequestDto {
  @IsEmail({}, { message: '이메일 형식이 올바르지 않아요.' })
  email: string;
}

// 새 비밀번호 규칙은 가입과 같다(PRD 7장: 8자 이상)
export class ResetConfirmDto {
  @IsEmail({}, { message: '이메일 형식이 올바르지 않아요.' })
  email: string;

  @Matches(/^\d{6}$/, { message: '메일로 받은 6자리 숫자를 입력해 주세요.' })
  code: string;

  @IsString()
  @MinLength(8, { message: '비밀번호는 8자 이상으로 입력해 주세요.' })
  newPassword: string;
}
