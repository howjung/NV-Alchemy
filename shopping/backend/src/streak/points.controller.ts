import { Controller, Get } from '@nestjs/common';
import { UserId } from '../auth/user-id.decorator';
import { StreakService } from './streak.service';

@Controller('points')
export class PointsController {
  constructor(private readonly streak: StreakService) {}

  @Get() // GET /points (로그인 필요)
  find(@UserId() userId: number) {
    return this.streak.points(userId);
  }
}
