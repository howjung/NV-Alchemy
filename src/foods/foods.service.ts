import { Injectable, OnModuleInit } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { ILike, Repository } from 'typeorm';
import { Food } from './entities/food.entity';

// 출처: 식품의약품안전처 음식 DB(2026-11-25). 전체 중 식단 관리에 쓸 32개만 추림.
// serving(1인분)은 원본의 '식품중량'. 원본이 분석 기준량(100g)뿐인 4개는 제안값. 자세한 기준은 docs/식품DB_발췌.csv
// shortcut: 코드에 넣은 고정 목록이라 음식을 늘리려면 코드를 고쳐야 함. 100개를 넘으면 CSV 가져오기 스크립트로 교체
const SEED = [
  { name: '김치찌개', unit: 'g', calories: 61, carbs: 2.98, protein: 3.77, fat: 3.75, serving: 400 },
  { name: '된장찌개', unit: 'g', calories: 46, carbs: 4.44, protein: 3.38, fat: 1.63, serving: 200 },
  { name: '부대찌개', unit: 'g', calories: 123, carbs: 10.27, protein: 5.86, fat: 6.49, serving: 600 },
  { name: '비빔밥', unit: 'g', calories: 142, carbs: 18.84, protein: 6.86, fat: 4.32, serving: 450 },
  { name: '김밥', unit: 'g', calories: 140, carbs: 19.98, protein: 4.84, fat: 4.55, serving: 230 },
  { name: '라면', unit: 'g', calories: 82, carbs: 13.65, protein: 1.72, fat: 2.28, serving: 550 },
  { name: '떡볶이', unit: 'g', calories: 144, carbs: 25.96, protein: 3.51, fat: 2.96, serving: 180 },
  { name: '제육볶음', unit: 'ml', calories: 151, carbs: 5.73, protein: 12.20, fat: 8.39, serving: 200 }, // 제안값
  { name: '삼겹살구이', unit: 'g', calories: 467, carbs: 0.35, protein: 22.56, fat: 41.69, serving: 200 },
  { name: '잡곡밥', unit: 'g', calories: 146, carbs: 29.33, protein: 5.30, fat: 0.87, serving: 200 },
  { name: '미역국', unit: 'g', calories: 12, carbs: 0.87, protein: 0.65, fat: 0.61, serving: 400 },
  { name: '볶음밥', unit: 'g', calories: 183, carbs: 33.97, protein: 5.56, fat: 2.76, serving: 350 },
  { name: '칼국수', unit: 'g', calories: 77, carbs: 14.90, protein: 3.30, fat: 0.49, serving: 700 },
  { name: '짜장면', unit: 'ml', calories: 153, carbs: 29.14, protein: 5.30, fat: 2.57, serving: 600 },
  { name: '짬뽕', unit: 'g', calories: 58, carbs: 8.26, protein: 2.79, fat: 1.54, serving: 800 },
  { name: '삼계탕', unit: 'g', calories: 101, carbs: 3.84, protein: 10.68, fat: 4.80, serving: 900 },
  { name: '갈비탕', unit: 'g', calories: 54, carbs: 0.40, protein: 8.51, fat: 2.06, serving: 670 },
  { name: '순대', unit: 'g', calories: 187, carbs: 35.73, protein: 2.75, fat: 3.64, serving: 220 },
  { name: '밥', unit: 'g', calories: 166, carbs: 37.33, protein: 3.36, fat: 0.32, serving: 210 }, // 제안값
  { name: '샐러드', unit: 'g', calories: 145, carbs: 5.10, protein: 1.16, fat: 13.35, serving: 160 },
  { name: '삶은 달걀', unit: 'g', calories: 150, carbs: 0.63, protein: 12.80, fat: 10.65, serving: 50 }, // 제안값
  { name: '계란 프라이', unit: 'g', calories: 208, carbs: 5.15, protein: 15.73, fat: 13.78, serving: 60 },
  { name: '계란말이', unit: 'g', calories: 193, carbs: 1.45, protein: 17.21, fat: 13.21, serving: 100 },
  { name: '계란찜', unit: 'ml', calories: 119, carbs: 1.66, protein: 11.10, fat: 7.01, serving: 110 },
  { name: '찐 고구마', unit: 'g', calories: 139, carbs: 32.47, protein: 1.67, fat: 0.24, serving: 200 },
  { name: '삶은 밤고구마', unit: 'g', calories: 132, carbs: 30.17, protein: 2.45, fat: 0.12, serving: 150 }, // 제안값
  { name: '현미밥', unit: 'g', calories: 172, carbs: 38.90, protein: 3.10, fat: 0.47, serving: 230 },
  { name: '연어구이', unit: 'g', calories: 234, carbs: 0.20, protein: 24.78, fat: 14.94, serving: 100 },
  { name: '두부부침', unit: 'g', calories: 140, carbs: 2.07, protein: 10.92, fat: 9.77, serving: 100 },
  { name: '닭가슴살 샐러드', unit: 'g', calories: 135, carbs: 5.36, protein: 7.17, fat: 9.49, serving: 150 },
  { name: '양상추 샐러드', unit: 'ml', calories: 78, carbs: 4.84, protein: 1.10, fat: 6.29, serving: 85 },
  { name: '브로콜리무침', unit: 'ml', calories: 32, carbs: 7.01, protein: 1.60, fat: 0.25, serving: 50 },
];

@Injectable()
export class FoodsService implements OnModuleInit {
  constructor(@InjectRepository(Food) private foods: Repository<Food>) {}

  // 서버가 켜질 때 한 번 실행. 이름 기준으로 넣거나 고친다(1인분처럼 새로 생긴 값도 기존 DB에 채워진다)
  async onModuleInit() {
    await this.foods.upsert(SEED, ['name']);
  }

  // 이름에 검색어가 들어간 음식(영문 대소문자 무시). 검색어가 없으면 이름순 앞 20개
  search(q: string) {
    return this.foods.find({ where: { name: ILike(`%${q}%`) }, order: { name: 'ASC' }, take: 20 });
  }
}
