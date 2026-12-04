import { Body, Controller, Post } from '@nestjs/common';
import { AuthService } from './auth.service';
import { LoginDto } from './dto/login.dto';
import { ResetConfirmDto, ResetRequestDto } from './dto/password-reset.dto';
import { SignupDto } from './dto/signup.dto';
import { Public } from './public.decorator';

@Public() // 이 컨트롤러의 API는 로그인 없이 호출할 수 있다
@Controller('auth')
export class AuthController {
  constructor(private auth: AuthService) {}

  @Post('signup')
  signup(@Body() dto: SignupDto) {
    return this.auth.signup(dto);
  }

  @Post('login')
  login(@Body() dto: LoginDto) {
    return this.auth.login(dto);
  }

  // 비밀번호 찾기: 코드 받기 → 코드와 새 비밀번호로 바꾸기
  @Post('password-reset')
  requestReset(@Body() dto: ResetRequestDto) {
    return this.auth.requestReset(dto.email);
  }

  @Post('password-reset/confirm')
  confirmReset(@Body() dto: ResetConfirmDto) {
    return this.auth.confirmReset(dto);
  }
}
