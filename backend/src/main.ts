// DB는 시간대 없는 timestamp라, 서버가 한국 시간으로 돌면(내 Mac) 9시간 어긋난다. Render처럼 UTC로 맞춘다
process.env.TZ = 'UTC';

import { ValidationPipe } from '@nestjs/common';
import { HttpAdapterHost, NestFactory } from '@nestjs/core';
import { AppModule } from './app.module';
import { UniqueViolationFilter } from './unique-violation.filter';
import { validationException } from './validation-error';

async function bootstrap() {
  const app = await NestFactory.create(AppModule);

  // 입력 규칙 검사. whitelist: 규칙에 없는 항목은 버린다(userId 위조 방지)
  // 오류 문구는 한 문장으로: DTO의 한국어 문구, 없으면 '입력값을 확인해 주세요.'(validation-error.ts)
  app.useGlobalPipes(new ValidationPipe({ whitelist: true, transform: true, exceptionFactory: validationException }));
  app.useGlobalFilters(new UniqueViolationFilter(app.get(HttpAdapterHost).httpAdapter));
  app.enableCors(); // 앱(웹 포함)에서의 요청 허용

  await app.listen(process.env.PORT ?? 3000);
}
void bootstrap();
