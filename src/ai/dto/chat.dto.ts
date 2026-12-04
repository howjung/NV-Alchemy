import { Type } from 'class-transformer';
import { ArrayMaxSize, ArrayMinSize, IsIn, IsString, Length, ValidateNested } from 'class-validator';
import { TipQueryDto } from './tip-query.dto';

export class ChatMessageDto {
  @IsIn(['user', 'model'])
  role: 'user' | 'model';

  @IsString()
  @Length(1, 500, { message: '질문은 500자까지 쓸 수 있어요.' })
  text: string;
}

// 대화 기록은 서버에 저장하지 않는다. 앱이 최근 대화(최대 10개)를 매번 같이 보낸다
export class ChatDto {
  @ValidateNested() @Type(() => TipQueryDto)
  goal: TipQueryDto;

  @ArrayMinSize(1) @ArrayMaxSize(10)
  @ValidateNested({ each: true }) @Type(() => ChatMessageDto)
  messages: ChatMessageDto[];
}
