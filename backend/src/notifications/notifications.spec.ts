import { jest } from '@jest/globals';
import { NotFoundException } from '@nestjs/common';
import { IsNull, Like, Not } from 'typeorm';
import { NotificationsService } from './notifications.service';

describe('알림', () => {
  let user: Record<string, boolean> = {};
  const repo = {
    manager: {
      findOneBy: jest.fn(async () => user),
      // 배송 단계 따라잡기(order-notify.ts): 결제된 주문이 없다
      transaction: jest.fn(async (cb: (m: unknown) => unknown) => cb({ find: async () => [] })),
    },
    find: jest.fn(async (_: unknown) => []),
    update: jest.fn(async (..._: unknown[]) => ({})),
    delete: jest.fn(async ({ id, userId }: { id: number; userId: number }) => ({
      affected: id === 5 && userId === 1 ? 1 : 0, // 1번 사용자의 5번 알림만 있다
    })),
  };
  const service = new NotificationsService(repo as never);

  beforeEach(() => jest.clearAllMocks());

  const shop = Like('order/%');

  it('내 알림만 최신순으로 50개까지 가져온다 (식단·크루·배송 세 종류)', async () => {
    user = {};
    await service.list(1);
    expect(repo.manager.transaction).toHaveBeenCalledTimes(1); // 지난 배송 단계 알림을 먼저 만든다
    expect(repo.find).toHaveBeenCalledWith({
      where: [
        { userId: 1, link: IsNull() },
        { userId: 1, link: Not(shop) },
        { userId: 1, link: shop },
      ],
      order: { createdAt: 'DESC', id: 'DESC' },
      take: 50,
    });
  });

  it('알림 설정에서 끈 종류는 빼고, 다 끄면 빈 목록', async () => {
    user = { alertMeal: false, alertCrew: true, alertShop: false };
    await service.list(1);
    expect(repo.find).toHaveBeenCalledWith(expect.objectContaining({ where: [{ userId: 1, link: Not(shop) }] }));
    jest.clearAllMocks();
    user = { alertMeal: true, alertCrew: false, alertShop: true };
    await service.list(1);
    expect(repo.find).toHaveBeenCalledWith(
      expect.objectContaining({ where: [{ userId: 1, link: IsNull() }, { userId: 1, link: shop }] }),
    );
    user = { alertMeal: false, alertCrew: false, alertShop: false };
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
