import { Controller, Delete, Get, Param, ParseIntPipe, Patch } from '@nestjs/common';
import { UserId } from '../auth/user-id.decorator';
import { NotificationsService } from './notifications.service';

@Controller('notifications')
export class NotificationsController {
  constructor(private readonly notifications: NotificationsService) {}

  @Get() // GET /notifications (로그인 필요, 최신순)
  list(@UserId() userId: number) {
    return this.notifications.list(userId);
  }

  // 앱의 send()가 응답을 JSON으로 읽으므로 본문 없는 204 대신 빈 객체를 준다
  @Patch('read') // PATCH /notifications/read: 모두 읽음
  async readAll(@UserId() userId: number) {
    await this.notifications.readAll(userId);
    return {};
  }

  @Patch(':id/read') // PATCH /notifications/3/read: 하나만 읽음(알림을 눌렀을 때)
  async read(@UserId() userId: number, @Param('id', ParseIntPipe) id: number) {
    await this.notifications.read(userId, id);
    return {};
  }

  @Delete(':id') // DELETE /notifications/3
  async remove(@UserId() userId: number, @Param('id', ParseIntPipe) id: number) {
    await this.notifications.remove(userId, id);
    return {};
  }
}
