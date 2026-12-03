import { EntityManager } from 'typeorm';
import { Post } from '../posts/entities/post.entity';
import { Notification } from '../notifications/entities/notification.entity';
import { User } from '../users/entities/user.entity';
import { Crew } from './entities/crew.entity';
import { CrewApplication } from './entities/crew-application.entity';

// 크루를 떠나거나 사라질 때 크루 인증 글은 크루와 연결이 끊기고,
// "크루만 공개"는 비공개로 바뀐다(PRD v22). userId가 없으면 크루 전체 글.
export async function detachPosts(m: EntityManager, crewId: number, userId?: number) {
  const where = userId === undefined ? { crewId } : { crewId, userId };
  await m.update(Post, { ...where, visibility: '크루만 공개' }, { visibility: '비공개' });
  await m.update(Post, where, { crewId: null, crew: false });
}

export async function leaveCrew(m: EntityManager, userId: number, crewId: number) {
  await detachPosts(m, crewId, userId);
  await m.update(User, { id: userId }, { crewId: null, role: 'MEMBER' });
}

export async function dissolveCrew(m: EntityManager, crewId: number) {
  // 크루장이 삭제(또는 탈퇴)하면 남은 크루원에게 알린다
  const crew = await m.findOneBy(Crew, { id: crewId });
  const members = await m.findBy(User, { crewId, role: 'MEMBER' });
  await m.save(Notification, members.map((u) => m.create(Notification, {
    userId: u.id, title: '크루 삭제', body: `'${crew?.name ?? '크루'}' 크루가 삭제됐어요.`, link: 'crew/explore',
  })));
  await detachPosts(m, crewId);
  await m.update(User, { crewId }, { crewId: null, role: 'MEMBER' });
  await m.delete(CrewApplication, { crewId });
  await m.delete(Crew, { id: crewId });
}
