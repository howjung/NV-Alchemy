import { Module } from '@nestjs/common';
import { TypeOrmModule } from '@nestjs/typeorm';
import { CrewReward } from '../crews/entities/crew-reward.entity';
import { PointUsage } from './entities/point-usage.entity';
import { RecordDay } from './entities/record-day.entity';
import { PointsController } from './points.controller';
import { StreakController } from './streak.controller';
import { StreakService } from './streak.service';

@Module({
  imports: [TypeOrmModule.forFeature([RecordDay, CrewReward, PointUsage])],
  controllers: [StreakController, PointsController],
  providers: [StreakService],
})
export class StreakModule {}
