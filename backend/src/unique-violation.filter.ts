import { ArgumentsHost, Catch, ConflictException, ExceptionFilter } from '@nestjs/common';
import { BaseExceptionFilter } from '@nestjs/core';
import { QueryFailedError } from 'typeorm';

// 같은 요청이 동시에 두 번 오면(버튼 연타) "확인 → 저장" 사이에 DB 중복 금지 제약에 걸린다.
// 그 경우만 409로 바꾸고, 나머지 DB 오류는 기존대로 500으로 둔다.
@Catch(QueryFailedError)
export class UniqueViolationFilter extends BaseExceptionFilter implements ExceptionFilter {
  catch(error: QueryFailedError, host: ArgumentsHost) {
    const code = (error.driverError as { code?: string } | undefined)?.code;
    const mapped = code === '23505' ? new ConflictException('이미 처리되었거나 중복된 요청이에요.') : error;
    super.catch(mapped, host);
  }
}
