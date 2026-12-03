import { Column, Entity, PrimaryGeneratedColumn } from 'typeorm';

// 식약처 음식 DB에서 추린 음식. 영양 값은 모두 기준량(100g 또는 100ml)당이다
@Entity()
export class Food {
  @PrimaryGeneratedColumn()
  id: number;

  @Column({ unique: true })
  name: string;

  @Column()
  unit: string; // 'g' 또는 'ml'

  @Column({ type: 'float' })
  calories: number; // kcal

  @Column({ type: 'float' })
  carbs: number; // g

  @Column({ type: 'float' })
  protein: number; // g

  @Column({ type: 'float' })
  fat: number; // g

  // 1인분 양(g 또는 ml). 앱이 먹은 양의 기본값으로 쓴다
  @Column({ type: 'float', default: 100 })
  serving: number;
}
