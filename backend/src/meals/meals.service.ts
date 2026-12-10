import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { EntityManager, Repository } from 'typeorm';
import { RecordDay } from '../streak/entities/record-day.entity';
import { Notification } from '../notifications/entities/notification.entity';
import { calcStreak, MILESTONES, todayKst } from '../streak/streak';
import { CreateMealDto } from './dto/create-meal.dto';
import { UpdateMealDto } from './dto/update-meal.dto';
import { Meal } from './entities/meal.entity';

// 모든 조회·수정·삭제에 userId 조건을 같이 걸어서, 남의 기록은 "없는 것"처럼 보이게 한다.
@Injectable()
export class MealsService {
  constructor(@InjectRepository(Meal) private meals: Repository<Meal>) {}

  async create(userId: number, dto: CreateMealDto) {
    // PRD: 식단은 오늘 날짜만 기록한다(지난 날짜를 채워 연속 기록을 만들 수 없게)
    if (dto.recordedDate !== todayKst()) {
      throw new BadRequestException('식단은 오늘 날짜만 기록할 수 있어요.');
    }
    // 식단과 기록한 날짜를 함께 저장한다. 하나라도 실패하면 둘 다 취소
    return this.meals.manager.transaction(async (m) => {
      // shortcut: 같은 순간에 두 번 기록하면 알림이 두 번 생길 수 있다. 필요하면 insert 결과로 판단
      const firstOfDay = !(await m.exists(RecordDay, { where: { userId, date: dto.recordedDate } }));
      const meal = await m.save(Meal, m.create(Meal, { ...dto, userId }));
      await m
        .createQueryBuilder()
        .insert()
        .into(RecordDay)
        .values({ userId, date: dto.recordedDate })
        .orIgnore() // 같은 날짜가 이미 있으면 넘어간다
        .updateEntity(false)
        .execute();
      if (firstOfDay) await this.notifyFirstRecord(m, userId, dto);
      return meal;
    });
  }

  // 하루 첫 기록이면 포인트 적립 알림, 연속 기록이 보상 구간(3·7·14일…)에 닿으면 보상 알림을 만든다
  private async notifyFirstRecord(m: EntityManager, userId: number, dto: CreateMealDto) {
    const dates = (await m.findBy(RecordDay, { userId })).map((row) => row.date);
    const { days } = calcStreak(dates, dto.recordedDate);
    const notes = [{ title: '식단 기록으로 5P를 받았어요', body: `오늘 ${dto.mealType} 식단을 기록했어요` }];
    if (MILESTONES.includes(days)) {
      notes.push({ title: `${days}일 연속 기록!`, body: '성장 보상에서 확인해 보세요' });
    }
    await m.save(Notification, notes.map((note) => m.create(Notification, { ...note, userId })));
  }

  findAll(userId: number, recordedDate?: string) {
    return this.meals.find({ where: { userId, ...(recordedDate && { recordedDate }) }, order: { recordedDate: 'ASC', id: 'ASC' } });
  }

  async findOne(userId: number, id: number) {
    const meal = await this.meals.findOneBy({ id, userId });
    if (!meal) throw new NotFoundException('식단 기록을 찾을 수 없어요.');
    return meal;
  }

  async update(userId: number, id: number, dto: UpdateMealDto) {
    const meal = await this.findOne(userId, id); // 내 기록인지 먼저 확인
    if (dto.recordedDate !== undefined && dto.recordedDate !== meal.recordedDate) {
      throw new BadRequestException('기록 날짜는 바꿀 수 없어요.');
    }
    await this.meals.update({ id, userId }, dto);
    return this.findOne(userId, id);
  }

  // [보강·하우정] 식단 사진: 내 기록에만 올리고 읽는다
  async setPhoto(userId: number, id: number, photo: Buffer) {
    await this.findOne(userId, id);
    await this.meals.update({ id, userId }, { photo, hasPhoto: true });
    return {};
  }

  async getPhoto(userId: number, id: number) {
    const meal = await this.meals
      .createQueryBuilder('meal')
      .addSelect('meal.photo')
      .where('meal.id = :id AND meal.userId = :userId', { id, userId })
      .getOne();
    if (!meal?.photo) throw new NotFoundException('사진이 없어요.');
    return meal.photo;
  }

  async remove(userId: number, id: number) {
    await this.findOne(userId, id);
    return this.meals.delete({ id, userId });
  }
}
