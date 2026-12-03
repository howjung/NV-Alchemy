import { jest } from '@jest/globals';
import { BadRequestException, ConflictException, ForbiddenException } from '@nestjs/common';
import { CrewsService } from './crews.service';

// 1번 크루(최대 3명)에 크루장 1번·크루원 2번, 3번은 크루 없음, 4번은 크루 없이 신청 중
describe('크루', () => {
  const crew = { id: 1, name: '아침 러닝', goal: '5kg', intro: '', maxMembers: 3 };
  const people: Record<number, { id: number; nickname: string; crewId: number | null; role: string }> = {
    1: { id: 1, nickname: '장', crewId: 1, role: 'LEADER' },
    2: { id: 2, nickname: '원', crewId: 1, role: 'MEMBER' },
    3: { id: 3, nickname: '새', crewId: null, role: 'MEMBER' },
    4: { id: 4, nickname: '대기', crewId: null, role: 'MEMBER' },
  };
  let joined = 2; // 가입 완료 인원
  const users = {
    findOneByOrFail: jest.fn(async ({ id }: { id: number }) => people[id]),
    countBy: jest.fn(async (_: unknown) => joined),
    findOneBy: jest.fn(async (_: unknown) => people[1]),
  };
  const notes = { save: jest.fn(async (v: unknown) => v), create: jest.fn((v: unknown) => v) };
  const crews = {
    findOneBy: jest.fn(async (_: unknown) => crew),
    findOneByOrFail: jest.fn(async (_: unknown) => crew),
    update: jest.fn(),
  };
  const applications = {
    existsBy: jest.fn(async ({ userId }: { userId: number }) => userId === 4),
    save: jest.fn(async (v: unknown) => v),
    create: jest.fn((v: unknown) => v),
    delete: jest.fn(async (_: unknown) => ({ affected: 1 })),
  };
  const service = new CrewsService(crews as never, applications as never, users as never, notes as never, {} as never);

  beforeEach(() => {
    joined = 2;
    jest.clearAllMocks();
  });

  it('이미 크루에 가입했으면 신청할 수 없다', async () => {
    await expect(service.apply(2, 1)).rejects.toThrow('이미 크루에 가입했어요');
  });

  it('신청은 한 번에 한 크루에만 할 수 있다', async () => {
    await expect(service.apply(4, 1)).rejects.toThrow(ConflictException);
    expect(applications.save).not.toHaveBeenCalled();
  });

  it('정원이 찬 크루에는 신청할 수 없다', async () => {
    joined = 3;
    await expect(service.apply(3, 1)).rejects.toThrow('정원이 가득 찬 크루예요.');
  });

  it('신청 취소는 내 신청을 지운다', async () => {
    await service.cancelApply(4);
    expect(applications.delete).toHaveBeenCalledWith({ userId: 4 });
  });

  it('정원 안이면 신청이 저장된다', async () => {
    await service.apply(3, 1);
    expect(applications.save).toHaveBeenCalledWith({ crewId: 1, userId: 3 });
    expect(notes.save).toHaveBeenCalledWith(expect.objectContaining({ userId: 1, title: '크루 가입 신청' }));
  });

  it('크루원은 신청 수락·추방·삭제를 할 수 없다', async () => {
    await expect(service.accept(2, 3)).rejects.toThrow(ForbiddenException);
    await expect(service.kick(2, 1)).rejects.toThrow(ForbiddenException);
    await expect(service.remove(2)).rejects.toThrow(ForbiddenException);
  });

  it('크루장은 스스로를 추방하거나 탈퇴할 수 없다', async () => {
    await expect(service.kick(1, 1)).rejects.toThrow(BadRequestException);
    await expect(service.leave(1)).rejects.toThrow('크루장은 탈퇴할 수 없어요');
  });

  it('최대 인원은 현재 가입 인원보다 작게 줄일 수 없다', async () => {
    await expect(service.update(1, { maxMembers: 1 })).rejects.toThrow(BadRequestException);
    expect(crews.update).not.toHaveBeenCalled();
  });
});
