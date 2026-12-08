import { CrewReward } from '../crews/entities/crew-reward.entity';
import { PointUsage } from './entities/point-usage.entity';
import { RecordDay } from './entities/record-day.entity';
import { parseGrantArgs, pointHistory } from './point-balance';

type Row = { userId: number; [key: string]: unknown };

describe('포인트 잔액·내역 (pointHistory)', () => {
  // 테이블별 줄을 돌려주는 가짜 EntityManager (userId 조건만 본다)
  const fakeManager = (tables: Map<unknown, Row[]>) => {
    const rows = async (entity: unknown, where: { userId: number }) =>
      (tables.get(entity) ?? []).filter((r) => r.userId === where.userId);
    return {
      find: (entity: unknown, { where }: { where: { userId: number } }) =>
        rows(entity, where),
      findBy: (entity: unknown, where: { userId: number }) =>
        rows(entity, where),
    } as never;
  };

  it('식단 기록 × 5P + 크루 리워드 + 사용·적립 내역, 날짜 최근 순', async () => {
    const m = fakeManager(
      new Map<unknown, Row[]>([
        [
          RecordDay,
          [
            { userId: 7, date: '2026-12-01' },
            { userId: 7, date: '2026-12-03' },
            { userId: 8, date: '2026-12-03' },
          ],
        ],
        [
          CrewReward,
          [{ userId: 7, date: '2026-12-02', reason: '크루 인증', amount: 20 }],
        ],
        [
          PointUsage,
          [
            {
              userId: 7,
              date: '2026-12-03',
              reason: '주문 결제 사용',
              amount: -1000,
            },
            {
              userId: 7,
              date: '2026-12-02',
              reason: '시연용 적립',
              amount: 3000,
            },
          ],
        ],
      ]) as never,
    );
    const { balance, history } = await pointHistory(m, 7);
    expect(balance).toBe(5 + 5 + 20 + 3000 - 1000);
    expect(history).toEqual([
      { date: '2026-12-03', amount: -1000, reason: '주문 결제 사용' },
      { date: '2026-12-03', amount: 5, reason: '식단 기록' },
      { date: '2026-12-02', amount: 3000, reason: '시연용 적립' },
      { date: '2026-12-02', amount: 20, reason: '크루 인증' },
      { date: '2026-12-01', amount: 5, reason: '식단 기록' },
    ]);
  });

  it('내역이 없으면 0P', async () => {
    expect(await pointHistory(fakeManager(new Map()), 7)).toEqual({
      balance: 0,
      history: [],
    });
  });
});

describe('시연용 적립 명령 인자 (parseGrantArgs)', () => {
  it('이메일과 1 이상의 정수 포인트를 받는다(이메일은 소문자로)', () => {
    expect(parseGrantArgs(['Smoke@Example.com', '3000'])).toEqual({
      email: 'smoke@example.com',
      amount: 3000,
    });
    expect(parseGrantArgs(['a@b.c', '1'])).toEqual({
      email: 'a@b.c',
      amount: 1,
    });
  });

  it('빠지거나 틀린 값은 안내 문구를 돌려준다', () => {
    for (const args of [
      [],
      ['a@b.c'],
      ['a@b.c', '0'],
      ['a@b.c', '-5'],
      ['a@b.c', '1.5'],
      ['a@b.c', '1e3'],
      ['a@b.c', '1000001'],
      ['a@b.c', '10', 'x'],
    ]) {
      expect(parseGrantArgs(args)).toHaveProperty('error');
    }
  });
});
