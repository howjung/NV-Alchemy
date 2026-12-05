import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { Product } from '../shop/entities/product.entity';
import { AddCartItemDto, MAX_QUANTITY, UpdateCartItemDto } from './dto/cart.dto';
import { CartItem } from './entities/cart-item.entity';

export const MAX_CART_LINES = 30;

// 모든 조회·수정·삭제에 userId 조건을 같이 걸어서, 남의 장바구니는 "없는 것"처럼 보이게 한다.
@Injectable()
export class CartService {
  constructor(
    @InjectRepository(CartItem) private items: Repository<CartItem>,
    @InjectRepository(Product) private products: Repository<Product>,
  ) {}

  /** 내 장바구니(담은 순서). 판매가 끝난 상품도 product.isActive=false로 함께 준다. */
  list(userId: number) {
    return this.items.find({ where: { userId }, relations: { product: true }, order: { id: 'ASC' } });
  }

  async add(userId: number, dto: AddCartItemDto) {
    const product = await this.products.findOneBy({ id: dto.productId, isActive: true });
    if (!product) throw new NotFoundException('판매 중인 상품이 아니에요.');
    const add = dto.quantity ?? 1;
    const existing = await this.items.findOneBy({ userId, productId: dto.productId });
    if (existing) {
      existing.quantity = Math.min(MAX_QUANTITY, existing.quantity + add);
      await this.items.save(existing);
    } else {
      if ((await this.items.countBy({ userId })) >= MAX_CART_LINES) {
        throw new BadRequestException(`장바구니에는 상품을 ${MAX_CART_LINES}종류까지 담을 수 있어요.`);
      }
      await this.items.save(this.items.create({ userId, productId: dto.productId, quantity: add }));
    }
    return this.list(userId);
  }

  async update(userId: number, id: number, dto: UpdateCartItemDto) {
    await this.findOne(userId, id);
    await this.items.update({ id, userId }, { quantity: dto.quantity });
    return this.list(userId);
  }

  async remove(userId: number, id: number) {
    await this.findOne(userId, id);
    await this.items.delete({ id, userId });
    return this.list(userId);
  }

  private async findOne(userId: number, id: number) {
    const item = await this.items.findOneBy({ id, userId });
    if (!item) throw new NotFoundException('장바구니에 없는 상품이에요.');
    return item;
  }
}
