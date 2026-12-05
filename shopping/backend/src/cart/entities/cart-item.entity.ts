import {
  Column,
  CreateDateColumn,
  Entity,
  Index,
  JoinColumn,
  ManyToOne,
  PrimaryGeneratedColumn,
  Unique,
} from 'typeorm';
import { Product } from '../../shop/entities/product.entity';

// 서버 장바구니. 다시 로그인하거나 기기를 바꿔도 남는다. 같은 상품은 한 줄(수량만 늘어남).
@Entity()
@Unique(['userId', 'productId'])
export class CartItem {
  @PrimaryGeneratedColumn()
  id: number;

  @Index()
  @Column()
  userId: number;

  @Column()
  productId: number;

  // 상품은 지우지 않고 isActive=false로만 바꾸므로 항상 남아 있다
  @ManyToOne(() => Product)
  @JoinColumn({ name: 'productId' })
  product: Product;

  @Column({ type: 'int' })
  quantity: number; // 1~99

  @CreateDateColumn()
  createdAt: Date;
}
