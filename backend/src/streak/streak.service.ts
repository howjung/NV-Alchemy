import { Injectable } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { RecordDay } from './entities/record-day.entity';
import { pointHistory } from './point-balance';
import { calcStreak, todayKst } from './streak';

@Injectable()
export class StreakService {
  constructor(@InjectRepository(RecordDay) private days: Repository<RecordDay>) {}

  async find(userId: number) {
    const rows = await this.days.findBy({ userId });
    return calcStreak(rows.map((row) => row.date), todayKst());
  }

  // PRD 4.4: 하루 첫 식단 기록에 5P. 기록한 날짜(record_day)가 하루 한 줄이고
  // 식단을 지워도 남으므로, 날짜 수 × 5P가 곧 적립 포인트다.
  // 크루 리워드와 사용·환급(point_usage)까지 더한 계산은 point-balance.ts (결제와 같은 계산)
  points(userId: number) {
    return pointHistory(this.days.manager, userId);
  }
}
