// 시연용 포인트 적립. 실행: npm run points:grant -- <이메일> <포인트>
// point_usage에 +포인트 / '시연용 적립' 한 줄을 넣는다. API로는 열지 않고 이 명령으로만 넣는다.
import { NestFactory } from '@nestjs/core';
import { DataSource } from 'typeorm';
import { AppModule } from '../app.module';
import { PointUsage } from '../streak/entities/point-usage.entity';
import {
  POINT_GRANT_REASON,
  parseGrantArgs,
  pointHistory,
} from '../streak/point-balance';
import { todayKst } from '../streak/streak';
import { User } from '../users/entities/user.entity';

async function main() {
  const args = parseGrantArgs(process.argv.slice(2));
  if ('error' in args) throw new Error(args.error);

  // 서버와 같은 설정으로 DB에 연결한다(HTTP 서버는 켜지 않음)
  const app = await NestFactory.createApplicationContext(AppModule, {
    logger: ['error', 'warn'],
  });
  try {
    const balance = await app.get(DataSource).transaction(async (m) => {
      const user = await m.findOneBy(User, { email: args.email });
      if (!user) throw new Error(`가입한 계정을 찾을 수 없어요: ${args.email}`);
      await m.insert(PointUsage, {
        userId: user.id,
        orderId: null,
        date: todayKst(),
        reason: POINT_GRANT_REASON,
        amount: args.amount,
      });
      return (await pointHistory(m, user.id)).balance;
    });
    console.log(
      `${args.email}에 ${args.amount}P를 넣었어요 ('${POINT_GRANT_REASON}'). 지금 잔액 ${balance}P`,
    );
  } finally {
    await app.close();
  }
}

main().catch((e: unknown) => {
  console.error(`실패: ${(e as Error).message}`);
  process.exitCode = 1;
});
