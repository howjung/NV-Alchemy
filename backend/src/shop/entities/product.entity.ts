import { Column, CreateDateColumn, Entity, PrimaryGeneratedColumn } from 'typeorm';

// 쇼핑 탭에 보여 줄 등록 상품. data/products.csv를 `npm run seed:products`로 넣는다.
@Entity()
export class Product {
  @PrimaryGeneratedColumn()
  id: number;

  @Column()
  name: string;

  @Column()
  type: string; // '식재료' | '밀키트' | '간식'

  @Column({ type: 'int' })
  price: number; // 등록(마지막 seed) 시점 가격, 원

  @Column()
  seller: string; // 판매처 (예: '쿠팡')

  // 같은 상품을 두 번 넣지 않도록 주소로 구분한다
  @Column({ unique: true })
  productUrl: string;

  @Column({ type: 'varchar', nullable: true })
  imageUrl: string | null;

  // 영양 정보는 CSV에 없으면 비워 둔다(지어내지 않는다)
  @Column({ type: 'float', nullable: true })
  calories: number | null;

  @Column({ type: 'float', nullable: true })
  carbs: number | null;

  @Column({ type: 'float', nullable: true })
  protein: number | null;

  @Column({ type: 'float', nullable: true })
  fat: number | null;

  // 영양 값의 기준량 (예: '100g당', '1팩(421g)당'). 없으면 null
  @Column({ type: 'varchar', nullable: true })
  nutritionBasis: string | null;

  // CSV에서 빠진 상품은 지우지 않고 false로 둔다(지난 주문이 이 상품을 가리킬 수 있어서)
  @Column({ default: true })
  isActive: boolean;

  @CreateDateColumn()
  createdAt: Date;
}
