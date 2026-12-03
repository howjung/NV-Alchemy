import { Body, Controller, Delete, Get, Param, ParseIntPipe, Patch, Post, Query } from '@nestjs/common';
import { UserId } from '../auth/user-id.decorator';
import { CrewsService } from './crews.service';
import { CreateCrewDto, UpdateCrewDto } from './dto/crew.dto';

// 모두 로그인 필요. "me"로 시작하는 경로는 :id보다 먼저 선언해야 한다.
@Controller('crews')
export class CrewsController {
  constructor(private readonly crews: CrewsService) {}

  @Get() // GET /crews?q=
  list(@UserId() userId: number, @Query('q') q = '') {
    return this.crews.list(userId, String(q).trim());
  }

  @Post()
  create(@UserId() userId: number, @Body() dto: CreateCrewDto) {
    return this.crews.create(userId, dto);
  }

  @Get('me')
  mine(@UserId() userId: number) {
    return this.crews.mine(userId);
  }

  @Patch('me')
  update(@UserId() userId: number, @Body() dto: UpdateCrewDto) {
    return this.crews.update(userId, dto);
  }

  @Delete('me')
  remove(@UserId() userId: number) {
    return this.crews.remove(userId);
  }

  @Delete('me/membership')
  leave(@UserId() userId: number) {
    return this.crews.leave(userId);
  }

  @Delete('me/application')
  cancelApply(@UserId() userId: number) {
    return this.crews.cancelApply(userId);
  }

  @Get('me/applicants')
  applicants(@UserId() userId: number) {
    return this.crews.applicants(userId);
  }

  @Post('me/applicants/:userId/accept')
  accept(@UserId() userId: number, @Param('userId', ParseIntPipe) applicantId: number) {
    return this.crews.accept(userId, applicantId);
  }

  @Delete('me/applicants/:userId')
  reject(@UserId() userId: number, @Param('userId', ParseIntPipe) applicantId: number) {
    return this.crews.reject(userId, applicantId);
  }

  @Get('me/members')
  members(@UserId() userId: number) {
    return this.crews.members(userId);
  }

  @Delete('me/members/:userId')
  kick(@UserId() userId: number, @Param('userId', ParseIntPipe) targetId: number) {
    return this.crews.kick(userId, targetId);
  }

  @Get(':id') // 가입 전 미리보기('me'보다 뒤에 두어 /crews/me와 겹치지 않게)
  preview(@UserId() userId: number, @Param('id', ParseIntPipe) id: number) {
    return this.crews.preview(userId, id);
  }

  @Post(':id/apply')
  apply(@UserId() userId: number, @Param('id', ParseIntPipe) id: number) {
    return this.crews.apply(userId, id);
  }
}
