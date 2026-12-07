import { FindOperator } from 'typeorm';
import { Post } from '../posts/entities/post.entity';
import { User } from '../users/entities/user.entity';
import { certification, rewardCertification, weekOf } from './crew-reward';
import { CrewReward } from './entities/crew-reward.entity';

// 엔티티별 배열로 흉내 낸 EntityManager. findBy의 Between만 해석한다
function fakeManager(users: Partial<User>[], posts: Partial<Post>[], rewards: Partial<CrewReward>[] = []) {
  const table = new Map<unknown, Record<string, unknown>[]>([
    [User, users as never],
    [Post, posts as never],
    [CrewReward, rewards as never],
  ]);
  const matches = (row: Record<string, unknown>, where: Record<string, unknown>) =>
    Object.entries(where).every(([k, v]) => {
      if (v instanceof FindOperator && v.type === 'between') {
        const [a, b] = v.value as unknown as [string, string];
        return (row[k] as string) >= a && (row[k] as string) <= b;
      }
      return row[k] === v;
    });
  const m = {
    findBy: async (entity: unknown, where: Record<string, unknown>) => table.get(entity)!.filter((r) => matches(r, where)),
    createQueryBuilder: () => ({
      insert: () => ({
        into: () => ({
          values: (v: Partial<CrewReward>) => ({
            orIgnore: () => ({ execute: async () => rewards.push(v) }),
          }),
        }),
      }),
    }),
  };
  return { m: m as never, rewards };
}

const daysAgo = (n: number) => new Date(Date.now() - n * 86_400_000);
const post = (userId: number, n = 0, hasPhoto = true) => ({ userId, crewId: 1, crew: true, hasPhoto, createdAt: daysAgo(n) });
const total = (rewards: Partial<CrewReward>[], userId: number) =>
  rewards.filter((r) => r.userId === userId).reduce((s, r) => s + r.amount!, 0);

describe('크루 리워드', () => {
  const two = [{ id: 1, crewId: 1 }, { id: 2, crewId: 1 }];

  it('주는 월요일부터 일요일까지다', () => {
    expect(weekOf('2026-12-03')).toEqual(['2026-11-30', '2026-12-06']); // 목요일
    expect(weekOf('2026-11-30')).toEqual(['2026-11-30', '2026-12-06']); // 월요일
    expect(weekOf('2026-12-06')).toEqual(['2026-11-30', '2026-12-06']); // 일요일
  });

  it('하루 첫 인증은 5P, 같은 날 다시 올려도 더 받지 않는다', async () => {
    const { m, rewards } = fakeManager(two, [post(1), post(1)]);
    await rewardCertification(m, 1, 1);
    await rewardCertification(m, 1, 1);
    expect(total(rewards, 1)).toBe(5);
  });

  it('전원이 인증하면 모두 20P를 더 받는다', async () => {
    const { m, rewards } = fakeManager(two, [post(1), post(2)]);
    await rewardCertification(m, 1, 1);
    await rewardCertification(m, 2, 1);
    expect(total(rewards, 1)).toBe(25);
    expect(total(rewards, 2)).toBe(25);
  });

  it('혼자인 크루는 전원 인증·연속 인증을 판정하지 않는다', async () => {
    const { m, rewards } = fakeManager([{ id: 1, crewId: 1 }], [post(1)]);
    await rewardCertification(m, 1, 1);
    expect(total(rewards, 1)).toBe(5);
    expect((await certification(m, 1)).streak).toBe(0);
  });

  it('사진 없는 크루 글은 인증으로 세지 않는다', async () => {
    const { m } = fakeManager(two, [post(1), post(2, 0, false)]);
    const cert = await certification(m, 1);
    expect(cert.certifiedToday).toEqual([1]);
    expect(cert.allToday).toBe(false);
  });

  it('7일째 전원 인증이면 50P를 더 받는다', async () => {
    const posts = [0, 1, 2, 3, 4, 5, 6].flatMap((n) => [post(1, n), post(2, n)]);
    const { m, rewards } = fakeManager(two, posts);
    expect((await certification(m, 1)).streak).toBe(7);
    await rewardCertification(m, 1, 1);
    expect(total(rewards, 1)).toBe(75); // 5 + 20 + 50
  });

  it('하루 한도 100P를 넘겨 주지 않는다', async () => {
    const today = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Seoul' }).format(new Date());
    const { m, rewards } = fakeManager(two, [post(1)], [
      { userId: 1, date: today, reason: '이전', amount: 98 },
    ]);
    await rewardCertification(m, 1, 1);
    expect(total(rewards, 1)).toBe(100);
  });
});
