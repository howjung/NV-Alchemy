import { IsOptional, Matches } from 'class-validator';

// GET /meals?recordedDate=2026-12-03 처럼 하루만 골라 받는다. 없으면 전체
export class FindMealsQueryDto {
  @IsOptional() @Matches(/^\d{4}-\d{2}-\d{2}$/, { message: 'recordedDate는 YYYY-MM-DD 형식이어야 해요.' })
  recordedDate?: string;
}
