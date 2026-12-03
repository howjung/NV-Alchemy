import { Injectable, NotFoundException } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { Notification } from './entities/notification.entity';

// 알림은 서버가 아는 사건(식단 기록)이 생길 때 meals 쪽에서 만든다. 여기서는 내 알림만 읽고 지운다.
@Injectable()
export class NotificationsService {
  constructor(@InjectRepository(Notification) private repo: Repository<Notification>) {}

  // shortcut: 최근 50개만 준다. 알림이 많아지면 페이지 나누기
  list(userId: number) {
    return this.repo.find({ where: { userId }, order: { id: 'DESC' }, take: 50 });
  }

  readAll(userId: number) {
    return this.repo.update({ userId, isRead: false }, { isRead: true });
  }

  // 알림 하나를 읽음으로. 남의 알림은 404
  async read(userId: number, id: number) {
    const { affected } = await this.repo.update({ id, userId }, { isRead: true });
    if (!affected) throw new NotFoundException('알림을 찾을 수 없어요.');
  }

  // 남의 알림은 "없는 것"처럼 404
  async remove(userId: number, id: number) {
    const { affected } = await this.repo.delete({ id, userId });
    if (!affected) throw new NotFoundException('알림을 찾을 수 없어요.');
  }
}
