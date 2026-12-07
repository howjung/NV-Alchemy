import { IsBoolean, IsIn, IsNotEmpty, IsOptional, IsString, MaxLength } from 'class-validator';

const VISIBILITY = ['공개', '비공개', '크루만 공개'];

// userId는 받지 않는다. 누구의 글인지는 토큰에서 정한다.
export class CreatePostDto {
  @IsString() @IsNotEmpty() @MaxLength(300)
  caption: string;

  @IsIn(['아침', '점심', '저녁', '간식'], { message: '끼니는 아침·점심·저녁·간식 중 하나예요.' })
  meal: string;

  @IsIn(VISIBILITY, { message: '공개 범위는 공개·비공개·크루만 공개 중 하나예요.' })
  visibility: string;

  @IsOptional() @IsBoolean()
  crew?: boolean;
}

// 내용·끼니·공개 범위를 고친다(사진은 PUT /posts/:id/photo로 바꾼다)
export class UpdatePostDto {
  @IsOptional() @IsIn(['아침', '점심', '저녁', '간식'], { message: '끼니는 아침·점심·저녁·간식 중 하나예요.' })
  meal?: string;

  @IsOptional() @IsString() @IsNotEmpty() @MaxLength(300)
  caption?: string;

  @IsOptional() @IsIn(VISIBILITY, { message: '공개 범위는 공개·비공개·크루만 공개 중 하나예요.' })
  visibility?: string;
}

export class CreateCommentDto {
  @IsString() @IsNotEmpty() @MaxLength(200)
  text: string;
}
