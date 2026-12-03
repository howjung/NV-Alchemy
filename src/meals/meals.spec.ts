import { jest } from '@jest/globals'; // ESM 모드에서는 jest 전역이 없다
import { BadRequestException, NotFoundException } from '@nestjs/common';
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

  it('지난 날짜로는 기록을 만들 수 없다', async () => {
    await expect(service.create(1, { recordedDate: '2000-01-01' } as never)).rejects.toThrow(BadRequestException);
  });
});
