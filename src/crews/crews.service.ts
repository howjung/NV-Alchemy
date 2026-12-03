import {
  BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException,
} from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { DataSource, ILike, In, Repository } from 'typeorm';
import { Notification } from '../notifications/entities/notification.entity';
import { Post } from '../posts/entities/post.entity';
import { User } from '../users/entities/user.entity';
import { dissolveCrew, leaveCrew } from './crew-ops';
import { certification, weekReward } from './crew-reward';
import { CreateCrewDto, UpdateCrewDto } from './dto/crew.dto';
import { CrewApplication } from './entities/crew-application.entity';
import { Crew } from './entities/crew.entity';

@Injectable()
export class CrewsService {
  constructor(
    @InjectRepository(Crew) private crews: Repository<Crew>,
    @InjectRepository(CrewApplication) private applications: Repository<CrewApplication>,
    @InjectRepository(User) private users: Repository<User>,
    @InjectRepository(Notification) private notes: Repository<Notification>,
    private dataSource: DataSource,
  ) {}

  private async me(userId: number) {
    return this.users.findOneByOrFail({ id: userId });
  }

  // 내가 크루장인 크루. 아니면 403
  private async leaderOf(userId: number) {
    const me = await this.me(userId);
    if (!me.crewId || me.role !== 'LEADER') throw new ForbiddenException('크루장만 할 수 있어요.');
    return me.crewId;
  }

  private async view(crew: Crew) {
    return { ...crew, members: await this.users.countBy({ crewId: crew.id }) };
  }

  // 크루 탐색: 이름·목표 검색, 카드마다 현재 인원과 내 상태(JOINED·PENDING)
  // shortcut: 최대 50개, 인원은 크루마다 센다. 크루가 많아지면 집계 쿼리·페이지 나누기
  async list(userId: number, q = '') {
    const me = await this.me(userId);
    const word = `%${q.replace(/[%_\\]/g, '\\$&')}%`;
    const crews = await this.crews.find({
      where: q ? [{ name: ILike(word) }, { goal: ILike(word) }] : {},
      order: { id: 'DESC' },
      take: 50,
    });
    const applied = await this.applications.findOneBy({ userId });
    return Promise.all(
      crews.map(async (c) => ({
        ...(await this.view(c)),
        status: me.crewId === c.id ? 'JOINED' : applied?.crewId === c.id ? 'PENDING' : null,
      })),
    );
  }

  // 가입 전 미리보기: 크루장, 연속 인증, 최근 공개 인증 사진(크루만 공개 글은 빼고 최대 6개)
  async preview(userId: number, id: number) {
    const crew = await this.crews.findOneBy({ id });
    if (!crew) throw new NotFoundException('크루를 찾을 수 없어요.');
    const [me, applied, cert, recent] = await Promise.all([
      this.me(userId),
      this.applications.findOneBy({ userId }),
      certification(this.dataSource.manager, id),
      this.dataSource.manager.find(Post, {
        where: { crewId: id, crew: true, hasPhoto: true, visibility: '공개' },
        order: { id: 'DESC' },
        take: 6,
        select: { id: true },
      }),
    ]);
    return {
      ...crew,
      members: cert.members.length,
      leader: cert.members.find((u) => u.role === 'LEADER')?.nickname ?? null,
      streak: cert.streak,
      photoPostIds: recent.map((p) => p.id),
      status: me.crewId === id ? 'JOINED' : applied?.crewId === id ? 'PENDING' : null,
    };
  }

  async create(userId: number, dto: CreateCrewDto) {
    return this.dataSource.transaction(async (m) => {
      const me = await m.findOneByOrFail(User, { id: userId });
      if (me.crewId) throw new ConflictException('이미 크루에 가입했어요. 탈퇴한 뒤 만들 수 있어요.');
      await m.delete(CrewApplication, { userId }); // 만들면 대기 중이던 신청은 사라진다
      const crew = await m.save(m.create(Crew, { ...dto, goal: dto.goal ?? '', maxMembers: dto.maxMembers ?? 5 }));
      await m.update(User, { id: userId }, { crewId: crew.id, role: 'LEADER' });
      return { ...crew, members: 1 };
    });
  }

  // 내 크루와 내 역할. 신청 중이면 applied에 그 크루가 온다.
  async mine(userId: number) {
    const me = await this.me(userId);
    const crew = me.crewId ? await this.crews.findOneBy({ id: me.crewId }) : null;
    const app = await this.applications.findOneBy({ userId });
    const appliedCrew = app ? await this.crews.findOneBy({ id: app.crewId }) : null;
    const cert = crew ? await certification(this.dataSource.manager, crew.id) : null;
    return {
      crew: crew ? await this.view(crew) : null,
      role: crew ? me.role : null,
      streak: cert?.streak ?? 0, // 크루와 함께 연속 N일
      certifiedToday: cert?.certifiedToday ?? [], // 오늘 크루 인증한 크루원 userId
      weekReward: crew ? await weekReward(this.dataSource.manager, userId) : 0, // 이번 주 크루 리워드(최대 300P)
      applied: appliedCrew ? { id: appliedCrew.id, name: appliedCrew.name } : null,
    };
  }

  async apply(userId: number, crewId: number) {
    const me = await this.me(userId);
    if (me.crewId) throw new ConflictException('이미 크루에 가입했어요. 탈퇴한 뒤 신청할 수 있어요.');
    if (await this.applications.existsBy({ userId })) {
      throw new ConflictException('이미 신청 중인 크루가 있어요.');
    }
    const crew = await this.crews.findOneBy({ id: crewId });
    if (!crew) throw new NotFoundException('크루를 찾을 수 없어요.');
    if ((await this.users.countBy({ crewId })) >= crew.maxMembers) {
      throw new ConflictException('정원이 가득 찬 크루예요.');
    }
    await this.applications.save(this.applications.create({ crewId, userId }));
    const leader = await this.users.findOneBy({ crewId, role: 'LEADER' });
    if (leader) {
      await this.notes.save(this.notes.create({
        userId: leader.id, title: '크루 가입 신청', body: `${me.nickname}님이 '${crew.name}' 가입을 신청했어요.`,
        link: 'crew/applicants',
      }));
    }
    return {};
  }

  // 내가 낸 신청을 취소한다. 신청이 없으면 404
  async cancelApply(userId: number) {
    const { affected } = await this.applications.delete({ userId });
    if (!affected) throw new NotFoundException('신청 중인 크루가 없어요.');
    return {};
  }

  async applicants(userId: number) {
    const crewId = await this.leaderOf(userId);
    const rows = await this.applications.find({ where: { crewId }, order: { id: 'ASC' } });
    const users = await this.users.findBy({ id: In(rows.map((r) => r.userId)) });
    const name = new Map(users.map((u) => [u.id, u.nickname]));
    return rows.map((r) => ({ userId: r.userId, nickname: name.get(r.userId) ?? '알 수 없음', createdAt: r.createdAt }));
  }

  async accept(userId: number, applicantId: number) {
    const crewId = await this.leaderOf(userId);
    return this.dataSource.transaction(async (m) => {
      if (!(await m.existsBy(CrewApplication, { crewId, userId: applicantId }))) {
        throw new NotFoundException('가입 신청을 찾을 수 없어요.');
      }
      const crew = await m.findOneByOrFail(Crew, { id: crewId });
      if ((await m.countBy(User, { crewId })) >= crew.maxMembers) {
        throw new ConflictException('정원이 가득 찬 크루예요.');
      }
      await m.update(User, { id: applicantId }, { crewId, role: 'MEMBER' });
      await m.delete(CrewApplication, { userId: applicantId });
      await m.save(Notification, m.create(Notification, {
        userId: applicantId, title: '크루 가입 수락', body: `'${crew.name}' 크루에 가입했어요.`, link: 'crew',
      }));
      return {};
    });
  }

  // 거절: 신청을 지운다(다시 신청할 수 있다). PRD N14는 미확정이라 제안값을 따랐다
  async reject(userId: number, applicantId: number) {
    const crewId = await this.leaderOf(userId);
    const { affected } = await this.applications.delete({ crewId, userId: applicantId });
    if (!affected) throw new NotFoundException('가입 신청을 찾을 수 없어요.');
    const crew = await this.crews.findOneByOrFail({ id: crewId });
    await this.notes.save(this.notes.create({
      userId: applicantId, title: '크루 가입 거절', body: `'${crew.name}' 가입 신청이 거절됐어요.`,
      link: 'crew/explore',
    }));
    return {};
  }

  async members(userId: number) {
    const me = await this.me(userId);
    if (!me.crewId) throw new NotFoundException('가입한 크루가 없어요.');
    const rows = await this.users.findBy({ crewId: me.crewId });
    return rows
      .map((u) => ({ userId: u.id, nickname: u.nickname, role: u.role, mine: u.id === userId, hasPhoto: u.hasPhoto }))
      .sort((a, b) => Number(b.role === 'LEADER') - Number(a.role === 'LEADER'));
  }

  async kick(userId: number, targetId: number) {
    const crewId = await this.leaderOf(userId);
    if (targetId === userId) throw new BadRequestException('크루장은 추방할 수 없어요.');
    return this.dataSource.transaction(async (m) => {
      if (!(await m.existsBy(User, { id: targetId, crewId }))) {
        throw new NotFoundException('크루원을 찾을 수 없어요.');
      }
      await leaveCrew(m, targetId, crewId);
      const crew = await m.findOneByOrFail(Crew, { id: crewId });
      await m.save(Notification, m.create(Notification, {
        userId: targetId, title: '크루 추방', body: `'${crew.name}' 크루에서 내보내졌어요.`, link: 'crew/explore',
      }));
      return {};
    });
  }

  async update(userId: number, dto: UpdateCrewDto) {
    const crewId = await this.leaderOf(userId);
    const members = await this.users.countBy({ crewId });
    if (dto.maxMembers !== undefined && dto.maxMembers < members) {
      throw new BadRequestException(`현재 가입 인원(${members}명)보다 작게 줄일 수 없어요.`);
    }
    const name = dto.name?.trim();
    if (dto.name !== undefined && !name) throw new BadRequestException('크루 이름을 입력해 주세요.');
    await this.crews.update({ id: crewId }, { ...dto, ...(name ? { name } : {}) });
    return this.view(await this.crews.findOneByOrFail({ id: crewId }));
  }

  async remove(userId: number) {
    const crewId = await this.leaderOf(userId);
    await this.dataSource.transaction((m) => dissolveCrew(m, crewId));
    return {};
  }

  // 크루원 탈퇴. 크루장은 탈퇴 없이 삭제만 가능하다(PRD)
  async leave(userId: number) {
    const me = await this.me(userId);
    if (!me.crewId) throw new NotFoundException('가입한 크루가 없어요.');
    if (me.role === 'LEADER') {
      throw new BadRequestException('크루장은 탈퇴할 수 없어요. 크루를 삭제해 주세요.');
    }
    await this.dataSource.transaction((m) => leaveCrew(m, userId, me.crewId!));
    return {};
  }
}
