import { jest } from '@jest/globals';
import { BadRequestException } from '@nestjs/common';
import { hashPassword, verifyPassword } from './password';
import { AuthService } from './auth.service';

type Row = Record<string, unknown>;

function setup(row: Row | null) {
  const updates: Row[] = [];
  const repo = {
    findOne: jest.fn(async () => (row ? { ...row } : null)),
    update: jest.fn(async (_id: number, patch: Row) => {
      updates.push(patch);
      if (row) Object.assign(row, patch);
    }),
  };
  const config = { get: () => undefined }; // 메일 키 없음 → 로그로 대체
  const service = new AuthService(repo as never, {} as never, config as never);
  return { service, repo, updates };
}

describe('비밀번호 찾기', () => {
  it('가입하지 않은 이메일도 같은 응답(가입 여부 숨김)', async () => {
    const { service, repo } = setup(null);
    await expect(service.requestReset('no@x.com')).resolves.toEqual({ ok: true });
    expect(repo.update).not.toHaveBeenCalled();
  });

  it('1분 안에 다시 요청하면 코드를 새로 만들지 않는다', async () => {
    const { service, repo } = setup({ id: 1, resetExpiresAt: new Date(Date.now() + 9.9 * 60_000) });
    await service.requestReset('a@x.com');
    expect(repo.update).not.toHaveBeenCalled();
  });

  it('맞는 코드면 비밀번호를 바꾸고, 틀리면 횟수를 올리고, 5번 틀리면 막는다', async () => {
    const row: Row = {
      id: 1,
      resetCodeHash: await hashPassword('123456'),
      resetExpiresAt: new Date(Date.now() + 60_000),
      resetTries: 0,
    };
    const { service, updates } = setup(row);
    const dto = { email: 'a@x.com', code: '000000', newPassword: 'newpass12' };

    await expect(service.confirmReset(dto)).rejects.toThrow(BadRequestException);
    expect(row.resetTries).toBe(1);

    await service.confirmReset({ ...dto, code: '123456' });
    const last = updates.at(-1)!;
    expect(await verifyPassword('newpass12', last.passwordHash as string)).toBe(true);
    expect(last.resetCodeHash).toBeNull();

    row.resetCodeHash = await hashPassword('123456');
    row.resetExpiresAt = new Date(Date.now() + 60_000);
    row.resetTries = 5;
    await expect(service.confirmReset({ ...dto, code: '123456' })).rejects.toThrow(BadRequestException);
  });

  it('만료된 코드는 받지 않는다', async () => {
    const { service } = setup({
      id: 1,
      resetCodeHash: await hashPassword('123456'),
      resetExpiresAt: new Date(Date.now() - 1000),
      resetTries: 0,
    });
    await expect(
      service.confirmReset({ email: 'a@x.com', code: '123456', newPassword: 'newpass12' }),
    ).rejects.toThrow(BadRequestException);
  });
});
