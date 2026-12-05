import { Transform, Type } from 'class-transformer';
import { IsBoolean, IsInt, IsOptional, Max, Min } from 'class-validator';

// GET /shop/recommendations?refresh=true&calories=…&carbs=…&protein=…&fat=…
// 목표는 /ai/tip처럼 앱이 프로필로 계산해 보낸다(홈 화면 목표와 같은 값).
// 서버 user.dailyCalorieGoal은 앱이 저장하지 않는 값이라 쓰지 않는다. 그래서 calories는 필수.
export class RecommendationQueryDto {
  @IsOptional()
  @Transform(({ value }) => value === true || value === 'true')
  @IsBoolean()
  refresh?: boolean;

  @Type(() => Number) @IsInt() @Min(500) @Max(10000)
  calories: number;

  @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(2000)
  carbs?: number;

  @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(2000)
  protein?: number;

  @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(2000)
  fat?: number;
}
