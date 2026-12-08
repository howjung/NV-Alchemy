import { EntityManager } from 'typeorm';
import { CrewReward } from '../crews/entities/crew-reward.entity';
import { PointUsage } from './entities/point-usage.entity';
import { RecordDay } from './entities/record-day.entity';

export const MEAL_POINT = 5;
export const POINT_USE_REASON = '주문 결제 사용';
export const POINT_REFUND_REASON = '주문 취소 환급';
export const POINT_GRANT_REASON = '시연용 적립';
export const POINT_GRANT_MAX = 1_000_000;

export type PointRow = { date: string; amount: number; reason: string };

// 포인트 잔액은 저장하지 않고 매번 더한다(PRD 4.4, 약관 제9조).
//   식단 기록한 날짜(record_day) × 5P + 크루 리워드(crew_reward) + 사용·환급·시연용 적립(point_usage)
// 결제할 때도 같은 계산을 쓰도록 EntityManager(트랜잭션 안의 것 포함)를 받는다.
export async function pointHistory(m: EntityManager, userId: number) {
  const days = await m.find(RecordDay, {
    where: { userId },
    order: { date: 'DESC' },
  });
  const rewards = await m.findBy(CrewReward, { userId });
  const usages = await m.find(PointUsage, {
    where: { userId },
    order: { id: 'DESC' },
  });
  // 같은 날짜 안에서는 사용·적립 내역(최근 것부터)을 위에 둔다
  const history: PointRow[] = [
    ...usages.map((u) => ({
      date: u.date,
      amount: u.amount,
      reason: u.reason,
    })),
    ...days.map((row) => ({
      date: row.date,
      amount: MEAL_POINT,
      reason: '식단 기록',
    })),
    ...rewards.map((r) => ({
      date: r.date,
      amount: r.amount,
      reason: r.reason,
    })),
  ].sort((a, b) => b.date.localeCompare(a.date));
  return { balance: history.reduce((sum, h) => sum + h.amount, 0), history };
}

/** npm run points:grant -- <이메일> <포인트> 의 인자 확인. 틀리면 error에 안내 문구. */
export function parseGrantArgs(
  args: string[],
): { email: string; amount: number } | { error: string } {
  const [email, points] = args;
  if (!email || !points || args.length !== 2)
    return { error: '사용법: npm run points:grant -- <이메일> <포인트>' };
  if (!/^[1-9]\d*$/.test(points) || Number(points) > POINT_GRANT_MAX) {
    return {
      error: `포인트는 1~${POINT_GRANT_MAX} 사이의 정수로 적어 주세요.`,
    };
  }
  return { email: email.trim().toLowerCase(), amount: Number(points) };
}
