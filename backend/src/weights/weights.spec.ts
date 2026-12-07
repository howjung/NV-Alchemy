import { jest } from '@jest/globals';
import { BadRequestException } from '@nestjs/common';
import { todayKst } from '../streak/streak';
import { WeightsService } from './weights.service';

describe('체중: 미래 날짜 차단', () => {
  const mine = { id: 1, userId: 1, weight: 70, recordedDate: '2026-11-01' };
  const repo = {
    findOneBy: jest.fn(async (_where: unknown) => mine),
    create: jest.fn((x: unknown) => x),
    save: jest.fn(async (x: unknown) => x),
    update: jest.fn(),
  };
  const service = new WeightsService(repo as never);
  const future = '2999-01-01';

  beforeEach(() => jest.clearAllMocks());

  it('미래 날짜로는 만들 수 없다', async () => {
    await expect(service.create(1, { weight: 70, recordedDate: future })).rejects.toThrow(BadRequestException);
    expect(repo.save).not.toHaveBeenCalled();
  });

  it('오늘 날짜는 만들 수 있다', async () => {
    await service.create(1, { weight: 70, recordedDate: todayKst() });
    expect(repo.save).toHaveBeenCalled();
  });

  it('날짜를 미래로 고칠 수 없다', async () => {
    await expect(service.update(1, 1, { recordedDate: future })).rejects.toThrow(BadRequestException);
    expect(repo.update).not.toHaveBeenCalled();
  });

  it('날짜 없이 체중만 고치는 것은 된다', async () => {
    await service.update(1, 1, { weight: 69 });
    expect(repo.update).toHaveBeenCalled();
  });
});
