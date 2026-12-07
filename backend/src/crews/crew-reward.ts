import { Between, EntityManager } from 'typeorm';
import { Post } from '../posts/entities/post.entity';
import { calcStreak, todayKst } from '../streak/streak';
import { User } from '../users/entities/user.entity';
import { CrewReward } from './entities/crew-reward.entity';

// 약관 제9조: 크루 인증 5P, 전원 인증 20P, 7일 연속 50P. 크루 리워드는 하루 100P·주간(월~일) 300P까지
export const DAY_LIMIT = 100;
export const WEEK_LIMIT = 300;

const kstDate = (at: Date) => todayKst(at);

// 그 날짜가 속한 주의 월요일·일요일('YYYY-MM-DD')
export function weekOf(date: string): [string, string] {
  const d = new Date(`${date}T00:00:00Z`);
  const monday = new Date(d.getTime() - ((d.getUTCDay() + 6) % 7) * 86_400_000);
  const sunday = new Date(monday.getTime() + 6 * 86_400_000);
  return [monday.toISOString().slice(0, 10), sunday.toISOString().slice(0, 10)];
}

// 크루원 전원이 크루 인증 글을 올린 날짜들. 가입 멤버가 2명 미만이면 판정하지 않는다(PRD 4.5)
// shortcut: 지금 크루원 기준으로 크루 글을 모두 읽어 계산한다. 크루·글이 많아지면 날짜별 집계 테이블
export async function certification(m: EntityManager, crewId: number) {
  const members = await m.findBy(User, { crewId });
  const posts = await m.findBy(Post, { crewId, crew: true, hasPhoto: true }); // 사진이 있어야 인증
  const byDay = new Map<string, Set<number>>();
  for (const p of posts) {
    const day = kstDate(p.createdAt);
    byDay.set(day, (byDay.get(day) ?? new Set()).add(p.userId));
  }
  const today = todayKst();
  const allDays = members.length < 2
    ? []
    : [...byDay].filter(([, ids]) => members.every((u) => ids.has(u.id))).map(([day]) => day);
  return {
    members,
    certifiedToday: [...(byDay.get(today) ?? [])].filter((id) => members.some((u) => u.id === id)),
    streak: calcStreak(allDays, today).days, // 오늘 전원 인증 전이면 어제까지의 연속을 유지한다
    allToday: allDays.includes(today),
  };
}

// 이번 주에 받은 크루 리워드 합계
export async function weekReward(m: EntityManager, userId: number, today = todayKst()) {
  const rows = await m.findBy(CrewReward, { userId, date: Between(...weekOf(today)) });
  return rows.reduce((sum, r) => sum + r.amount, 0);
}

// 한도 안에서 적립한다. 이미 받은 보상(같은 날·같은 사유)은 다시 넣지 않는다
async function give(m: EntityManager, userId: number, crewId: number, reason: string, amount: number) {
  const today = todayKst();
  const dayRows = await m.findBy(CrewReward, { userId, date: today });
  if (dayRows.some((r) => r.reason === reason)) return;
  const dayLeft = DAY_LIMIT - dayRows.reduce((sum, r) => sum + r.amount, 0);
  const weekLeft = WEEK_LIMIT - (await weekReward(m, userId, today));
  const granted = Math.min(amount, dayLeft, weekLeft);
  if (granted <= 0) return;
  await m.createQueryBuilder().insert().into(CrewReward)
    .values({ userId, crewId, date: today, reason, amount: granted })
    .orIgnore() // 두 사람이 동시에 올려 같은 보상을 두 번 넣으려 해도 한 번만 남는다
    .execute();
}

// 크루 인증 글을 올린 직후 부른다
export async function rewardCertification(m: EntityManager, userId: number, crewId: number) {
  await give(m, userId, crewId, '크루 인증', 5);
  const { members, streak, allToday } = await certification(m, crewId);
  if (!allToday) return;
  for (const u of members) await give(m, u.id, crewId, '전원 인증', 20);
  if (streak > 0 && streak % 7 === 0) {
    for (const u of members) await give(m, u.id, crewId, '7일 연속 인증', 50);
  }
}
