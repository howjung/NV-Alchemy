import { jest } from '@jest/globals';
import { NotFoundException } from '@nestjs/common';
import { NotificationsService } from './notifications.service';

describe('알림', () => {
  const repo = {
    find: jest.fn(async (_: unknown) => []),
    update: jest.fn(async (..._: unknown[]) => ({})),
    delete: jest.fn(async ({ id, userId }: { id: number; userId: number }) => ({
      affected: id === 5 && userId === 1 ? 1 : 0, // 1번 사용자의 5번 알림만 있다
    })),
  };
  const service = new NotificationsService(repo as never);

  beforeEach(() => jest.clearAllMocks());

  it('내 알림만 최신순으로 50개까지 가져온다', async () => {
    await service.list(1);
    expect(repo.find).toHaveBeenCalledWith({ where: { userId: 1 }, order: { id: 'DESC' }, take: 50 });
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
