import { jest } from '@jest/globals';
import { BadRequestException } from '@nestjs/common';
import { hashPassword } from '../auth/password';
import { UsersService } from './users.service';

describe('본인 확인', () => {
  it('비밀번호가 틀리면 탈퇴·변경 전에 막는다', async () => {
    const passwordHash = await hashPassword('right1234');
    const repo = { findOne: jest.fn(async () => ({ id: 1, passwordHash })) };
    const service = new UsersService(repo as never, {} as never);
    await expect(service.checkPassword(1, 'wrong1234')).rejects.toThrow(BadRequestException);
    await expect(service.checkPassword(1, 'right1234')).resolves.toBeUndefined();
  });
});
