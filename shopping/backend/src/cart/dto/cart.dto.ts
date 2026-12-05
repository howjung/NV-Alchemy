import { IsInt, IsOptional, Max, Min } from 'class-validator';

export const MAX_QUANTITY = 99;

// POST /cart { productId, quantity? } : 담기(이미 있으면 수량을 더한다)
export class AddCartItemDto {
  @IsInt() @Min(1)
  productId: number;

  @IsOptional() @IsInt() @Min(1) @Max(MAX_QUANTITY)
  quantity?: number;
}

// PATCH /cart/:id { quantity } : 수량 바꾸기
export class UpdateCartItemDto {
  @IsInt() @Min(1) @Max(MAX_QUANTITY)
  quantity: number;
}
