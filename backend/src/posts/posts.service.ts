import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { In, Repository } from 'typeorm';
import { rewardCertification } from '../crews/crew-reward';
import { Crew } from '../crews/entities/crew.entity';
import { Notification } from '../notifications/entities/notification.entity';
import { User } from '../users/entities/user.entity';
import { CreateCommentDto, CreatePostDto, UpdatePostDto } from './dto/post.dto';
import { PostComment } from './entities/post-comment.entity';
import { PostLike } from './entities/post-like.entity';
import { Post } from './entities/post.entity';

@Injectable()
export class PostsService {
  constructor(
    @InjectRepository(Post) private posts: Repository<Post>,
    @InjectRepository(PostLike) private likes: Repository<PostLike>,
    @InjectRepository(PostComment) private comments: Repository<PostComment>,
    @InjectRepository(User) private users: Repository<User>,
    @InjectRepository(Notification) private notes: Repository<Notification>,
  ) {}

  // 글쓴이에게 반응 알림을 남긴다. 내 글에 내가 반응한 경우는 알리지 않는다
  private async notify(post: Post, userId: number, title: string, body: (nickname: string) => string) {
    if (post.userId === userId) return;
    const me = await this.users.findOneByOrFail({ id: userId });
    await this.notes.save(this.notes.create({ userId: post.userId, title, body: body(me.nickname), link: `post/${post.id}` }));
  }

  // 내가 볼 수 있는 글: 모두에게 공개된 글 + 내 글(비공개·크루만 공개 포함)
  // + 같은 크루 멤버가 "크루만 공개"로 올린 글
  private async visible(userId: number) {
    const { crewId } = await this.users.findOneByOrFail({ id: userId });
    return [
      { visibility: '공개' },
      { userId },
      ...(crewId ? [{ visibility: '크루만 공개', crewId }] : []),
    ];
  }

  // 남의 비공개 글은 "없는 글"처럼 404
  private async findVisible(userId: number, id: number) {
    const where = (await this.visible(userId)).map((w) => ({ ...w, id }));
    const post = await this.posts.findOne({ where });
    if (!post) throw new NotFoundException('게시물을 찾을 수 없어요.');
    return post;
  }

  // shortcut: 최근 100개만, 좋아요·댓글 수는 글마다 합쳐 센다. 글이 많아지면 페이지 나누기·집계 쿼리
  async list(userId: number) {
    const posts = await this.posts.find({ where: await this.visible(userId), order: { id: 'DESC' }, take: 100 });
    return this.withCounts(userId, posts);
  }

  // 한 사람의 게시물(그 사람 프로필 화면). 내가 볼 수 있는 글만
  async byUser(userId: number, authorId: number) {
    // "내 글" 조건은 내 프로필일 때만 남긴다. 그대로 덮어쓰면 남의 비공개 글까지 보이게 된다
    const where = (await this.visible(userId))
      .filter((w) => !('userId' in w) || w.userId === authorId)
      .map((w) => ({ ...w, userId: authorId }));
    const posts = await this.posts.find({ where, order: { id: 'DESC' }, take: 100 });
    return this.withCounts(userId, posts);
  }

  // 크루 피드: 내 크루의 인증 글. 크루원의 비공개 글은 빼고 내 글은 모두 보인다
  async crewFeed(userId: number) {
    const { crewId } = await this.users.findOneByOrFail({ id: userId });
    if (!crewId) return [];
    const posts = await this.posts.find({
      where: [
        { crewId, crew: true, visibility: In(['공개', '크루만 공개']) },
        { crewId, crew: true, userId },
      ],
      order: { id: 'DESC' },
      take: 100,
    });
    return this.withCounts(userId, posts);
  }

  private async withCounts(userId: number, posts: Post[]) {
    if (!posts.length) return [];
    const ids = posts.map((p) => p.id);
    const [likes, comments, authors] = await Promise.all([
      this.likes.findBy({ postId: In(ids) }),
      this.comments.findBy({ postId: In(ids) }),
      this.users.findBy({ id: In([...new Set(posts.map((p) => p.userId))]) }),
    ]);
    const nickname = new Map(authors.map((u) => [u.id, u.nickname]));
    const crewIds = [...new Set(posts.map((p) => p.crewId).filter((id) => id !== null))];
    const crews = crewIds.length ? await this.posts.manager.findBy(Crew, { id: In(crewIds) }) : [];
    const crewName = new Map(crews.map((c) => [c.id, c.name]));
    return posts.map((p) => ({
      ...p,
      crewName: p.crewId === null ? null : (crewName.get(p.crewId) ?? null), // 크루 인증 글 표시용
      author: nickname.get(p.userId) ?? '알 수 없음',
      authorHasPhoto: authors.find((u) => u.id === p.userId)?.hasPhoto ?? false,
      mine: p.userId === userId,
      likes: likes.filter((l) => l.postId === p.id).length,
      liked: likes.some((l) => l.postId === p.id && l.userId === userId),
      commentCount: comments.filter((c) => c.postId === p.id).length,
    }));
  }

  async create(userId: number, dto: CreatePostDto) {
    const { crewId } = await this.users.findOneByOrFail({ id: userId });
    const crew = dto.crew ?? false;
    // 크루 인증 글과 "크루만 공개"는 크루에 가입한 사람만 올릴 수 있다(PRD v22)
    if ((crew || dto.visibility === '크루만 공개') && !crewId) {
      throw new BadRequestException('크루에 가입한 뒤에 쓸 수 있어요.');
    }
    const inCrew = crew || dto.visibility === '크루만 공개';
    // 크루 인증 리워드는 사진이 올라갈 때(setPhoto) 판정한다
    return this.posts.save(this.posts.create({ ...dto, crew, crewId: inCrew ? crewId : null, userId }));
  }

  async update(userId: number, id: number, dto: UpdatePostDto) {
    if (dto.visibility === '크루만 공개') {
      const post = await this.posts.findOneBy({ id, userId });
      const { crewId } = await this.users.findOneByOrFail({ id: userId });
      if (!post) throw new NotFoundException('게시물을 찾을 수 없어요.');
      if (!crewId) throw new BadRequestException('크루에 가입한 뒤에 쓸 수 있어요.');
      await this.posts.update({ id, userId }, { crewId });
    }
    const { affected } = await this.posts.update({ id, userId }, dto); // 내 글만 바뀐다
    if (!affected) throw new NotFoundException('게시물을 찾을 수 없어요.');
    return this.posts.findOneByOrFail({ id });
  }

  async setPhoto(userId: number, id: number, photo: Buffer) {
    const post = await this.posts.findOneBy({ id, userId });
    if (!post) throw new NotFoundException('게시물을 찾을 수 없어요.');
    await this.posts.update({ id, userId }, { photo, hasPhoto: true });
    // 식단 인증 = 사진 + 끼니 + 한마디(PRD 4.5). 크루 인증 글은 사진이 처음 올라갈 때 리워드를 판정한다
    if (post.crew && post.crewId && !post.hasPhoto) {
      await rewardCertification(this.posts.manager, userId, post.crewId).catch((e) => console.error('크루 리워드 실패', e));
    }
    return {};
  }

  async getPhoto(userId: number, id: number) {
    await this.findVisible(userId, id);
    const post = await this.posts
      .createQueryBuilder('post')
      .addSelect('post.photo')
      .where('post.id = :id', { id })
      .getOne();
    if (!post?.photo) throw new NotFoundException('사진이 없어요.');
    return post.photo;
  }

  async remove(userId: number, id: number) {
    const post = await this.posts.findOneBy({ id, userId });
    if (!post) throw new NotFoundException('게시물을 찾을 수 없어요.');
    await this.posts.manager.transaction(async (m) => {
      await m.delete(PostLike, { postId: id });
      await m.delete(PostComment, { postId: id });
      await m.delete(Post, { id });
    });
    return {};
  }

  // 좋아요는 눌렀다 다시 누르면 취소(PRD 4.5)
  async toggleLike(userId: number, id: number) {
    const post = await this.findVisible(userId, id);
    const mine = await this.likes.findOneBy({ postId: id, userId });
    if (mine) await this.likes.delete({ id: mine.id });
    else {
      await this.likes.save(this.likes.create({ postId: id, userId }));
      await this.notify(post, userId, '좋아요', (n) => `${n}님이 내 게시물을 좋아해요.`); // 취소할 때는 알리지 않는다
    }
    return { liked: !mine, likes: await this.likes.countBy({ postId: id }) };
  }

  async listComments(userId: number, id: number) {
    await this.findVisible(userId, id);
    const rows = await this.comments.find({ where: { postId: id }, order: { id: 'ASC' } });
    const authors = rows.length ? await this.users.findBy({ id: In([...new Set(rows.map((r) => r.userId))]) }) : [];
    return rows.map((c) => this.commentView(c, userId, authors.find((u) => u.id === c.userId)?.hasPhoto ?? false));
  }

  private commentView(c: PostComment, userId: number, hasPhoto: boolean) {
    return {
      id: c.id, userId: c.userId, author: c.author, text: c.text, createdAt: c.createdAt,
      authorHasPhoto: hasPhoto, mine: c.userId === userId,
    };
  }

  // 댓글 삭제: 내가 쓴 댓글, 또는 내 글에 달린 댓글
  async removeComment(userId: number, postId: number, commentId: number) {
    const post = await this.findVisible(userId, postId);
    const comment = await this.comments.findOneBy({ id: commentId, postId });
    if (!comment || (comment.userId !== userId && post.userId !== userId)) {
      throw new NotFoundException('댓글을 찾을 수 없어요.');
    }
    await this.comments.delete({ id: commentId });
    return {};
  }

  // shortcut: 불꽃은 저장하지 않고 알림만 보낸다(1회 제한은 앱이 기억). 불꽃 수를 보여 줘야 하면 테이블 추가
  async sendFlame(userId: number, id: number) {
    const post = await this.findVisible(userId, id);
    await this.notify(post, userId, '불꽃', (n) => `${n}님이 내 게시물에 불꽃을 보냈어요.`);
    return {};
  }

  async addComment(userId: number, id: number, dto: CreateCommentDto) {
    const post = await this.findVisible(userId, id);
    const text = dto.text.trim();
    if (!text) throw new BadRequestException('댓글 내용을 입력해 주세요.'); // 공백만 보낸 경우
    const me = await this.users.findOneByOrFail({ id: userId });
    const saved = await this.comments.save(this.comments.create({ postId: id, userId, author: me.nickname, text }));
    await this.notify(post, userId, '댓글', (n) => `${n}님이 댓글을 남겼어요: ${text.slice(0, 30)}`);
    return this.commentView(saved, userId, me.hasPhoto);
  }
}
