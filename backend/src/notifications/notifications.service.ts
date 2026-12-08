import { Injectable, NotFoundException } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { IsNull, Like, Not, Repository } from 'typeorm';
import { ORDER_LINK_PREFIX, catchUpDelivery } from '../orders/order-notify';
import { User } from '../users/entities/user.entity';
import { Notification } from './entities/notification.entity';

// 알림은 서버가 아는 사건(식단 기록)이 생길 때 meals 쪽에서 만든다. 여기서는 내 알림만 읽고 지운다.
@Injectable()
export class NotificationsService {
  constructor(@InjectRepository(Notification) private repo: Repository<Notification>) {}

  // shortcut: 최근 50개만 준다. 알림이 많아지면 페이지 나누기
  // 알림 설정에서 끈 종류는 빼고 준다. 식단 기록 알림은 link가 없고, 크루·반응 알림은 link가 있다
  // shortcut: 종류를 link로 가른다. 알림 종류가 늘면 notification에 kind 컬럼을 둔다
  // 주문·배송 알림(link 'order/…')은 "배송" 설정(alertShop)으로 가르고, 시각이 지난 배송 단계 알림을 먼저 만든다
  async list(userId: number) {
    await this.repo.manager.transaction((m) => catchUpDelivery(m, userId));
    const user = await this.repo.manager.findOneBy(User, { id: userId });
    const order = Like(`${ORDER_LINK_PREFIX}%`);
    const kinds = [
      ...(user?.alertMeal === false ? [] : [{ userId, link: IsNull() }]),
      // NOT LIKE는 link가 null인 식단 알림도 빼 준다
      ...(user?.alertCrew === false ? [] : [{ userId, link: Not(order) }]),
      ...(user?.alertShop === false ? [] : [{ userId, link: order }]),
    ];
    if (!kinds.length) return [];
    // 배송 알림은 열 때 실제 단계 시각으로 만들어서 시각 순으로 준다
    return this.repo.find({ where: kinds, order: { createdAt: 'DESC', id: 'DESC' }, take: 50 });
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
