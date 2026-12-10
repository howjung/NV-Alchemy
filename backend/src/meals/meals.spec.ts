import { jest } from '@jest/globals'; // ESM 모드에서는 jest 전역이 없다
import { BadRequestException, NotFoundException } from '@nestjs/common';
import { Notification } from '../notifications/entities/notification.entity';
import { todayKst } from '../streak/streak';
import { MealsService } from './meals.service';

// 1번 사용자의 식단 기록 id=10만 있는 가짜 저장소. 2번 사용자가 접근하면 막혀야 한다.
describe('식단: 남의 기록 차단', () => {
  const mine = { id: 10, userId: 1, recordedDate: '2026-11-01' };
  const repo = {
    findOneBy: jest.fn(async ({ id, userId }) => (id === mine.id && userId === mine.userId ? mine : null)),
    update: jest.fn(),
    delete: jest.fn(),
  };
  const service = new MealsService(repo as never);

  beforeEach(() => jest.clearAllMocks());

  it('남의 기록은 조회할 수 없다', async () => {
    await expect(service.findOne(2, 10)).rejects.toThrow(NotFoundException);
    await expect(service.findOne(1, 10)).resolves.toBe(mine);
  });

  it('남의 기록은 수정할 수 없다', async () => {
    await expect(service.update(2, 10, { foodName: '해킹' })).rejects.toThrow(NotFoundException);
    expect(repo.update).not.toHaveBeenCalled();
  });

  it('남의 기록은 삭제할 수 없다', async () => {
    await expect(service.remove(2, 10)).rejects.toThrow(NotFoundException);
    expect(repo.delete).not.toHaveBeenCalled();
  });

  it('[보강·하우정] 남의 기록에는 사진을 올릴 수 없다', async () => {
    await expect(service.setPhoto(2, 10, Buffer.from('x'))).rejects.toThrow(NotFoundException);
    expect(repo.update).not.toHaveBeenCalled();
    await service.setPhoto(1, 10, Buffer.from('x'));
    expect(repo.update).toHaveBeenCalledWith({ id: 10, userId: 1 }, { photo: Buffer.from('x'), hasPhoto: true });
  });

  it('지난 날짜로는 기록을 만들 수 없다', async () => {
    await expect(service.create(1, { recordedDate: '2000-01-01' } as never)).rejects.toThrow(BadRequestException);
  });
});

// 식단을 처음 기록하는 날에만 알림이 생기고, 연속 기록이 보상 구간(3일)에 닿으면 하나 더 생긴다
describe('식단 기록 알림', () => {
  const today = todayKst();
  const daysAgo = (n: number) => todayKst(new Date(Date.now() - n * 86_400_000));

  // 트랜잭션 안의 manager를 흉내 낸다. alreadyToday: 오늘 기록이 이미 있는지, past: 지난 기록 날짜
  const setup = (alreadyToday: boolean, past: string[]) => {
    const saved: unknown[][] = [];
    const m = {
      exists: jest.fn(async () => alreadyToday),
      create: (_: unknown, value: unknown) => value,
      save: jest.fn(async (entity: unknown, value: unknown) => {
        if (entity === Notification) saved.push(value as unknown[]);
        return value;
      }),
      findBy: jest.fn(async () => [...past, today].map((date) => ({ date }))),
      createQueryBuilder: () => {
        const q: Record<string, unknown> = {};
        for (const name of ['insert', 'into', 'values', 'orIgnore', 'updateEntity']) q[name] = () => q;
        q.execute = async () => ({});
        return q;
      },
    };
    const repo = { manager: { transaction: async (run: (m: unknown) => unknown) => run(m) } };
    return { service: new MealsService(repo as never), saved };
  };
  const meal = { mealType: '아침', foodName: '밥', recordedDate: today } as never;

  it('하루 첫 기록이면 포인트 알림 하나', async () => {
    const { service, saved } = setup(false, []);
    await service.create(1, meal);
    expect(saved).toHaveLength(1);
    expect(saved[0]).toMatchObject([{ userId: 1, title: '식단 기록으로 5P를 받았어요' }]);
  });

  it('3일 연속이 되면 보상 알림이 하나 더', async () => {
    const { service, saved } = setup(false, [daysAgo(1), daysAgo(2)]);
    await service.create(1, meal);
    expect(saved[0]).toHaveLength(2);
    expect(saved[0][1]).toMatchObject({ title: '3일 연속 기록!' });
  });

  it('같은 날 두 번째 기록에는 알림이 없다', async () => {
    const { service, saved } = setup(true, []);
    await service.create(1, meal);
    expect(saved).toHaveLength(0);
  });
});
