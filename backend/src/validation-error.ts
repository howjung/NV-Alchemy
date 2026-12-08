import { BadRequestException, ValidationError } from '@nestjs/common';

// 입력 검사(ValidationPipe) 오류 문구를 한 문장으로 맞춘다.
// DTO에 한국어 문구를 직접 단 검사(예: '이메일 형식이 올바르지 않아요.')는 그 문구를 쓰고,
// class-validator의 영어 기본 문구('quantity must not be greater than 99' 등)는 아래 한 문장으로 바꾼다.
// 서비스 코드가 직접 던지는 한국어 오류는 여기를 지나지 않으므로 그대로다.
export const VALIDATION_FALLBACK = '입력값을 확인해 주세요.';
const HANGUL = /[가-힣]/;

/** 검사 오류(중첩된 목록 안의 항목 포함)의 문구들을 순서대로. */
function messages(errors: ValidationError[]): string[] {
  return errors.flatMap((e) => [
    ...Object.values(e.constraints ?? {}),
    ...messages(e.children ?? []),
  ]);
}

/** 한글 문구가 있으면 처음 것, 없으면 '입력값을 확인해 주세요.' */
export function validationMessage(errors: ValidationError[]): string {
  return messages(errors).find((m) => HANGUL.test(m)) ?? VALIDATION_FALLBACK;
}

/** ValidationPipe의 exceptionFactory. 응답: { statusCode: 400, message: '한 문장', error: 'Bad Request' } */
export const validationException = (errors: ValidationError[]) =>
  new BadRequestException(validationMessage(errors));
