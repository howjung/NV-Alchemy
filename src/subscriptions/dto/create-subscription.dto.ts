import { IsIn, IsInt, Max, Min } from 'class-validator';
import { MAX_QUANTITY } from '../../cart/dto/cart.dto';
import { CYCLES, type Cycle } from '../entities/subscription.entity';

// POST /subscriptions { productId, quantity, cycle } : 금액은 받지 않는다(서버가 계산)
export class CreateSubscriptionDto {
  @IsInt() @Min(1)
  productId: number;

  @IsInt() @Min(1) @Max(MAX_QUANTITY)
  quantity: number;

  @IsIn(CYCLES, { message: '주기는 1주, 2주, 4주 중에서 골라 주세요.' })
  cycle: Cycle;
}
