import { Module } from '@nestjs/common';
import { TypeOrmModule } from '@nestjs/typeorm';
import { Notification } from '../notifications/entities/notification.entity';
import { User } from '../users/entities/user.entity';
import { CrewsController } from './crews.controller';
import { CrewsService } from './crews.service';
import { CrewApplication } from './entities/crew-application.entity';
import { CrewReward } from './entities/crew-reward.entity';
import { Crew } from './entities/crew.entity';

@Module({
  imports: [TypeOrmModule.forFeature([Crew, CrewApplication, CrewReward, User, Notification])],
  controllers: [CrewsController],
  providers: [CrewsService],
})
export class CrewsModule {}
