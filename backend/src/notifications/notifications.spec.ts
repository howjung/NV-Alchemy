import { jest } from '@jest/globals';
import { NotFoundException } from '@nestjs/common';
import { IsNull, Not } from 'typeorm';
import { NotificationsService } from './notifications.service';

describe('알림', () => {
  let user: Record<string, boolean> = {};
  const repo = {
    manager: { findOneBy: jest.fn(async () => user) },
    find: jest.fn(async (_: unknown) => []),
    update: jest.fn(async (..._: unknown[]) => ({})),
    delete: jest.fn(async ({ id, userId }: { id: number; userId: number }) => ({
      affected: id === 5 && userId === 1 ? 1 : 0, // 1번 사용자의 5번 알림만 있다
    })),
  };
  const service = new NotificationsService(repo as never);

  beforeEach(() => jest.clearAllMocks());

  it('내 알림만 최신순으로 50개까지 가져온다', async () => {
    user = {};
    await service.list(1);
    expect(repo.find).toHaveBeenCalledWith({
      where: [{ userId: 1, link: IsNull() }, { userId: 1, link: Not(IsNull()) }],
      order: { id: 'DESC' },
      take: 50,
    });
  });

  it('알림 설정에서 끈 종류는 빼고, 다 끄면 빈 목록', async () => {
    user = { alertMeal: false, alertCrew: true };
    await service.list(1);
    expect(repo.find).toHaveBeenCalledWith(expect.objectContaining({ where: [{ userId: 1, link: Not(IsNull()) }] }));
    user = { alertMeal: false, alertCrew: false };
    jest.clearAllMocks();
    await expect(service.list(1)).resolves.toEqual([]);
    expect(repo.find).not.toHaveBeenCalled();
  });

  it('모두 읽음은 내 읽지 않은 알림만 바꾼다', async () => {
    await service.readAll(1);
    expect(repo.update).toHaveBeenCalledWith({ userId: 1, isRead: false }, { isRead: true });
  });

  it('알림 하나 읽음은 내 알림만 바꾼다', async () => {
    repo.update.mockResolvedValueOnce({ affected: 0 });
    await expect(service.read(2, 5)).rejects.toThrow(NotFoundException);
    expect(repo.update).toHaveBeenCalledWith({ id: 5, userId: 2 }, { isRead: true });
  });

  it('남의 알림은 지울 수 없다', async () => {
    await expect(service.remove(2, 5)).rejects.toThrow(NotFoundException);
    await expect(service.remove(1, 5)).resolves.toBeUndefined();
  });
});
