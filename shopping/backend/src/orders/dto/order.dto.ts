import { Type } from 'class-transformer';
import {
  ArrayMaxSize,
  ArrayMinSize,
  IsArray,
  IsBoolean,
  IsInt,
  IsOptional,
  Max,
  Min,
  ValidateNested,
} from 'class-validator';
import { MAX_QUANTITY } from '../../cart/dto/cart.dto';

export class OrderLineDto {
  @IsInt() @Min(1)
  productId: number;

  @IsInt() @Min(1) @Max(MAX_QUANTITY)
  quantity: number;
}

// POST /orders { items: [{ productId, quantity }], fromCart? }  금액은 받지 않는다(서버가 계산).
export class CreateOrderDto {
  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(30)
  @ValidateNested({ each: true })
  @Type(() => OrderLineDto)
  items: OrderLineDto[];

  @IsOptional() @IsBoolean()
  fromCart?: boolean;
}
