import { jest } from '@jest/globals';
import { ConflictException } from '@nestjs/common';
import { BaseExceptionFilter } from '@nestjs/core';
import { QueryFailedError } from 'typeorm';
import { UniqueViolationFilter } from './unique-violation.filter';

describe('중복 저장 오류', () => {
  const passed = jest.spyOn(BaseExceptionFilter.prototype, 'catch').mockImplementation(() => undefined);
  const filter = new UniqueViolationFilter();
  const dbError = (code: string) => new QueryFailedError('INSERT', [], Object.assign(new Error('db'), { code }));

  beforeEach(() => passed.mockClear());

  it('중복 금지 위반(23505)은 409 한국어 문구로 바꾼다', () => {
    filter.catch(dbError('23505'), {} as never);
    const sent = passed.mock.calls[0][0] as ConflictException;
    expect(sent).toBeInstanceOf(ConflictException);
    expect(sent.message).toBe('이미 처리되었거나 중복된 요청이에요.');
  });

  it('다른 DB 오류는 그대로 넘긴다(500)', () => {
    const error = dbError('23503');
    filter.catch(error, {} as never);
    expect(passed.mock.calls[0][0]).toBe(error);
  });
});
