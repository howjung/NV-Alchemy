import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { DataSource, In, Repository } from 'typeorm';
import { Crew } from '../crews/entities/crew.entity';
import { dissolveCrew, leaveCrew } from '../crews/crew-ops';
import { CrewApplication } from '../crews/entities/crew-application.entity';
import { CrewReward } from '../crews/entities/crew-reward.entity';
import { PointUsage } from '../streak/entities/point-usage.entity';
import { Meal } from '../meals/entities/meal.entity';
import { Notification } from '../notifications/entities/notification.entity';
import { PostComment } from '../posts/entities/post-comment.entity';
import { PostLike } from '../posts/entities/post-like.entity';
import { Post } from '../posts/entities/post.entity';
import { CartItem } from '../cart/entities/cart-item.entity';
import { OrderItem } from '../orders/entities/order-item.entity';
import { Order } from '../orders/entities/order.entity';
import { RecordDay } from '../streak/entities/record-day.entity';
import { Subscription } from '../subscriptions/entities/subscription.entity';
import { Weight } from '../weights/entities/weight.entity';
import { Inquiry } from '../inquiries/entities/inquiry.entity';
import { hashPassword, verifyPassword } from '../auth/password';
import { ChangePasswordDto } from './dto/change-password.dto';
import { UpdateProfileDto } from './dto/update-profile.dto';
import { User } from './entities/user.entity';

const MIN_AGE = 14; // 최소 가입 연령(PRD 확정)
const MAX_AGE = 100;

// 오늘 기준 만 나이. 생일이 아직 안 지났으면 1을 뺀다.
function ageOf(birthDate: string, today = new Date()): number {
  const [y, m, d] = birthDate.split('-').map(Number);
  let age = today.getFullYear() - y;
  if (today.getMonth() + 1 < m || (today.getMonth() + 1 === m && today.getDate() < d)) age--;
  return age;
}

@Injectable()
export class UsersService {
  constructor(
    @InjectRepository(User) private users: Repository<User>,
    private dataSource: DataSource,
  ) {}

  async findMe(id: number) {
    const user = await this.users.findOneBy({ id });
    if (!user) throw new NotFoundException('계정을 찾을 수 없어요.');
    return user;
  }

  async updateMe(id: number, dto: UpdateProfileDto) {
    if (dto.birthDate !== undefined) {
      const age = ageOf(dto.birthDate);
      if (Number.isNaN(age) || age < MIN_AGE || age > MAX_AGE) {
        throw new BadRequestException(`만 ${MIN_AGE}세 이상 ${MAX_AGE}세 이하만 이용할 수 있어요.`);
      }
    }
    await this.users.update(id, dto);
    return this.findMe(id);
  }

  // 비밀번호 변경: 현재 비밀번호가 맞을 때만 바꾼다
  async changePassword(id: number, dto: ChangePasswordDto) {
    await this.checkPassword(id, dto.currentPassword);
    await this.users.update(id, { passwordHash: await hashPassword(dto.newPassword) });
    return {};
  }

  // 비밀번호 변경·탈퇴 전 본인 확인
  async checkPassword(id: number, password: string) {
    const user = await this.users.findOne({ where: { id }, select: { id: true, passwordHash: true } });
    if (!user || !(await verifyPassword(password, user.passwordHash))) {
      throw new BadRequestException('현재 비밀번호가 맞지 않아요.');
    }
  }

  async setPhoto(id: number, photo: Buffer) {
    await this.users.update(id, { photo, hasPhoto: true });
    return {};
  }

  // 다른 사람의 프로필: 공개해도 되는 것만(닉네임·사진 여부·소속 크루 이름)
  async profile(id: number) {
    const user = await this.users.findOneBy({ id });
    if (!user) throw new NotFoundException('사용자를 찾을 수 없어요.');
    const crew = user.crewId ? await this.dataSource.manager.findOneBy(Crew, { id: user.crewId }) : null;
    return { id: user.id, nickname: user.nickname, hasPhoto: user.hasPhoto, crewName: crew?.name ?? null };
  }

  async photo(id: number) {
    const user = await this.users.createQueryBuilder('user').addSelect('user.photo').where('user.id = :id', { id }).getOne();
    if (!user?.photo) throw new NotFoundException('사진이 없어요.');
    return user.photo;
  }

  // 회원 탈퇴: 본인의 계정과 기록을 한 번에 삭제한다(중간에 실패하면 전부 취소).
  // 쇼핑(모의 결제)의 장바구니·주문·주문 상품·데모 구독도 함께 지운다(탈퇴 안내 문구와 같게).
  remove(id: number) {
    return this.dataSource.transaction(async (m) => {
      // 크루장이 탈퇴하면 크루도 함께 사라지고, 크루원이면 크루에서 빠진다
      const me = await m.findOneBy(User, { id });
      if (me?.crewId) {
        if (me.role === 'LEADER') await dissolveCrew(m, me.crewId);
        else await leaveCrew(m, id, me.crewId);
      }
      await m.delete(CrewApplication, { userId: id });
      // 내 글(사진 포함)과 그 글의 좋아요·댓글, 내가 남긴 좋아요·댓글, 알림도 함께 지운다(PRD: 개인정보 삭제)
      const mine = (await m.find(Post, { where: { userId: id }, select: { id: true } })).map((p) => p.id);
      if (mine.length) {
        await m.delete(PostLike, { postId: In(mine) });
        await m.delete(PostComment, { postId: In(mine) });
        await m.delete(Post, { id: In(mine) });
      }
      await m.delete(PostLike, { userId: id });
      await m.delete(PostComment, { userId: id });
      await m.delete(Notification, { userId: id });
      await m.delete(CrewReward, { userId: id });
      await m.delete(PointUsage, { userId: id });
      // [보강·하우정] 1:1 문의 본문도 개인정보라 함께 지운다(예전엔 탈퇴 뒤에도 남음)
      await m.delete(Inquiry, { userId: id });
      await m.delete(CartItem, { userId: id });
      await m.delete(Subscription, { userId: id });
      const orders = await m.find(Order, { where: { userId: id }, select: { id: true } });
      if (orders.length) await m.delete(OrderItem, { orderRowId: In(orders.map((o) => o.id)) });
      await m.delete(Order, { userId: id });
      await m.delete(Weight, { userId: id });
      await m.delete(Meal, { userId: id });
      await m.delete(RecordDay, { userId: id });
      await m.delete(User, { id });
      return { deleted: true };
    });
  }
}
