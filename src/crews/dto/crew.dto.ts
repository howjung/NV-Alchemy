import { IsInt, IsNotEmpty, IsOptional, IsString, Max, MaxLength, Min } from 'class-validator';

const SIZE = { message: '최대 인원은 2명 이상 20명 이하예요.' };

export class CreateCrewDto {
  @IsString() @IsNotEmpty() @MaxLength(20)
  name: string;

  @IsOptional() @IsString() @MaxLength(40)
  goal?: string; // 예: 5kg 감량. PRD가 필수라고 하지 않아 비워도 된다

  @IsOptional() @IsString() @MaxLength(100)
  intro?: string;

  @IsOptional() @IsInt(SIZE) @Min(2, SIZE) @Max(20, SIZE)
  maxMembers?: number; // 기본 5명
}

// 고칠 수 있는 것은 최대 인원뿐이다(PRD: 현재 가입 인원보다 작게는 못 줄인다)
export class UpdateCrewDto {
  @IsInt(SIZE) @Min(2, SIZE) @Max(20, SIZE)
  maxMembers: number;
}
