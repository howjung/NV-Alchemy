import { Injectable } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { CrewReward } from '../crews/entities/crew-reward.entity';
import { RecordDay } from './entities/record-day.entity';
import { calcStreak, todayKst } from './streak';

const MEAL_POINT = 5;

@Injectable()
export class StreakService {
  constructor(
    @InjectRepository(RecordDay) private days: Repository<RecordDay>,
    @InjectRepository(CrewReward) private rewards: Repository<CrewReward>,
  ) {}

  async find(userId: number) {
    const rows = await this.days.findBy({ userId });
    return calcStreak(rows.map((row) => row.date), todayKst());
  }

  // PRD 4.4: 하루 첫 식단 기록에 5P. 기록한 날짜(record_day)가 하루 한 줄이고
  // 식단을 지워도 남으므로, 날짜 수 × 5P가 곧 적립 포인트다.
  // shortcut: 적립만 있고 사용·환급 내역이 없음. 쇼핑 결제를 서버에 붙일 때 point_ledger 테이블로 교체
  async points(userId: number) {
    const rows = await this.days.find({ where: { userId }, order: { date: 'DESC' } });
    const rewards = await this.rewards.findBy({ userId }); // 크루 리워드(약관 제9조)
    const history = [
      ...rows.map((row) => ({ date: row.date, amount: MEAL_POINT, reason: '식단 기록' })),
      ...rewards.map((r) => ({ date: r.date, amount: r.amount, reason: r.reason })),
    ].sort((a, b) => b.date.localeCompare(a.date));
    return { balance: history.reduce((sum, h) => sum + h.amount, 0), history };
  }
}
