// 상품 CSV를 product 테이블에 맞춘다. 실행: npm run seed:products [-- CSV경로]
// 같은 productUrl이면 CSV 값으로 갱신하고, CSV에서 빠진 상품은 지우지 않고 isActive=false로 둔다.
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { NestFactory } from '@nestjs/core';
import { DataSource } from 'typeorm';
import { AppModule } from '../app.module';
import { Product } from '../shop/entities/product.entity';
import { planSeed, readProducts } from '../shop/product-csv';

async function main() {
  const file = resolve(process.argv[2] ?? 'data/products.csv');
  const { products, warnings, keepUrls } = readProducts(readFileSync(file, 'utf8'));
  for (const w of warnings) console.warn(`경고: ${w}`);
  // 읽은 상품이 하나도 없으면(잘못된 파일 등) 전부 비활성화되는 일을 막는다
  if (!products.length) throw new Error('넣을 상품이 없어서 아무것도 바꾸지 않았어요.');

  // 서버와 같은 설정으로 DB에 연결한다(HTTP 서버는 켜지 않음)
  const app = await NestFactory.createApplicationContext(AppModule, { logger: ['error', 'warn'] });
  try {
    const result = await app.get(DataSource).transaction(async (m) => {
      const repo = m.getRepository(Product);
      const plan = planSeed(await repo.find(), products, keepUrls);
      if (plan.toInsert.length) await repo.insert(plan.toInsert);
      for (const { id, imageUrl, nutritionBasis, ...values } of plan.toUpdate) {
        // CSV에 이미지URL·영양기준 칸이 없으면(undefined) DB의 그 값은 그대로 둔다
        await repo.update(id, {
          ...values,
          ...(imageUrl !== undefined && { imageUrl }),
          ...(nutritionBasis !== undefined && { nutritionBasis }),
          isActive: true,
        });
      }
      if (plan.toDeactivate.length) await repo.update(plan.toDeactivate, { isActive: false });
      return plan;
    });
    console.log(`파일: ${file}`);
    console.log(
      `추가 ${result.toInsert.length} / 갱신 ${result.toUpdate.length} / 비활성 ${result.toDeactivate.length}` +
        ` / 변경 없음 ${result.unchanged} / 건너뜀(경고) ${warnings.filter((w) => w.includes('건너뜁니다')).length}`,
    );
  } finally {
    await app.close();
  }
}

main().catch((e: unknown) => {
  console.error(`실패: ${(e as Error).message}`);
  process.exitCode = 1;
});
