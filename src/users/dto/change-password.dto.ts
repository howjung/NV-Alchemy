import { IsNotEmpty, IsString, MinLength } from 'class-validator';

// 탈퇴할 때 본인 확인
export class DeleteAccountDto {
  @IsString() @IsNotEmpty({ message: '비밀번호를 입력해 주세요.' })
  password: string;
}

// 규칙은 가입과 같다(PRD 7장: 8자 이상)
export class ChangePasswordDto {
  @IsString() @IsNotEmpty({ message: '현재 비밀번호를 입력해 주세요.' })
  currentPassword: string;

  @IsString() @MinLength(8, { message: '비밀번호는 8자 이상으로 입력해 주세요.' })
  newPassword: string;
}
