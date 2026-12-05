import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { DataSource, In, Repository } from 'typeorm';
import { CartItem } from '../cart/entities/cart-item.entity';
import { Meal } from '../meals/entities/meal.entity';
import { OrderItem } from '../orders/entities/order-item.entity';
import { Order } from '../orders/entities/order.entity';
import { RecordDay } from '../streak/entities/record-day.entity';
import { Subscription } from '../subscriptions/entities/subscription.entity';
import { Weight } from '../weights/entities/weight.entity';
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

  // 회원 탈퇴: 본인의 계정과 기록을 한 번에 삭제한다(중간에 실패하면 전부 취소).
  // 쇼핑(모의 결제)의 장바구니·주문·주문 상품·데모 구독도 함께 지운다(탈퇴 안내 문구와 같게).
  remove(id: number) {
    return this.dataSource.transaction(async (m) => {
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
