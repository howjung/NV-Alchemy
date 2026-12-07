import { IsString, Length } from 'class-validator';

export class CreateInquiryDto {
  @IsString()
  @Length(1, 1000, { message: '문의 내용은 1~1000자로 입력해 주세요.' })
  content: string;
}
