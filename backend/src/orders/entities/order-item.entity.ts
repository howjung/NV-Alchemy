import { Column, Entity, Index, JoinColumn, ManyToOne, PrimaryGeneratedColumn, type Relation } from 'typeorm';
import { Order } from './order.entity';

// 주문에 담긴 상품 하나. 이름과 가격은 주문 당시 값을 남긴다(상품 정보가 나중에 바뀌어도 그대로).
@Entity()
export class OrderItem {
  @PrimaryGeneratedColumn()
  id: number;

  // order 테이블의 id(숫자). 토스 주문 번호(order.orderId)와 헷갈리지 않게 이름을 따로 둔다
  @Index()
  @Column()
  orderRowId: number;

  @ManyToOne(() => Order, (order) => order.items, { onDelete: 'CASCADE' })
  @JoinColumn({ name: 'orderRowId' })
  order: Relation<Order>; // Relation: 두 entity가 서로를 가리킬 때 ESM 순환 import 오류를 막는다

  @Column()
  productId: number;

  @Column()
  productName: string;

  @Column({ type: 'int' })
  price: number; // 주문 당시 1개 가격 (서버의 product.price)

  @Column({ type: 'int' })
  quantity: number;
}
