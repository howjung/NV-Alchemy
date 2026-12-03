import { jest } from '@jest/globals';
import { BadRequestException, NotFoundException } from '@nestjs/common';
import { PostsService } from './posts.service';

// 1번 사용자의 공개 글 10번, 1번 사용자의 비공개 글 11번만 있는 가짜 저장소
describe('게시물', () => {
  const rows = [
    { id: 10, userId: 1, visibility: '공개' },
    { id: 11, userId: 1, visibility: '비공개' },
  ];
  // where 조건 목록 중 하나라도 맞는 글을 찾는다(visible()이 만든 형태)
  const match = (where: Record<string, unknown> | Record<string, unknown>[]) =>
    rows.find((r) => [where].flat().some((w) => Object.entries(w).every(([k, v]) => (r as never)[k] === v)));

  const posts = {
    findOne: jest.fn(async ({ where }: { where: never }) => match(where) ?? null),
    findOneBy: jest.fn(async (w: never) => match(w) ?? null),
    update: jest.fn(async (w: { id: number; userId: number }) => ({ affected: match(w) ? 1 : 0 })),
  };
  const likes = {
    findOneBy: jest.fn(async (_: unknown): Promise<{ id: number } | null> => null),
    save: jest.fn(async (v: unknown) => v),
    create: jest.fn((v: unknown) => v),
    delete: jest.fn(async (_: unknown) => ({})),
    countBy: jest.fn(async (_: unknown) => 1),
  };
  const comments = { save: jest.fn(), create: jest.fn() };
  const users = { findOneByOrFail: jest.fn(async () => ({ nickname: '테스터' })) };
  const notes = { save: jest.fn(async (v: unknown) => v), create: jest.fn((v: unknown) => v) };
  const service = new PostsService(posts as never, likes as never, comments as never, users as never, notes as never);

  beforeEach(() => jest.clearAllMocks());

  it('남의 글은 수정할 수 없다', async () => {
    await expect(service.update(2, 10, { caption: '해킹' })).rejects.toThrow(NotFoundException);
  });

  it('남의 글은 삭제할 수 없다', async () => {
    await expect(service.remove(2, 10)).rejects.toThrow(NotFoundException);
  });

  it('남의 공개 글에는 좋아요를 누를 수 있지만 비공개 글은 없는 글처럼 막힌다', async () => {
    await expect(service.toggleLike(2, 10)).resolves.toEqual({ liked: true, likes: 1 });
    expect(notes.save).toHaveBeenCalledWith(expect.objectContaining({ userId: 1, title: '좋아요', link: 'post/10' }));
    await expect(service.toggleLike(2, 11)).rejects.toThrow(NotFoundException);
    expect(likes.save).toHaveBeenCalledTimes(1);
  });

  it('좋아요를 다시 누르면 취소된다', async () => {
    likes.findOneBy.mockResolvedValueOnce({ id: 7 });
    await expect(service.toggleLike(2, 10)).resolves.toMatchObject({ liked: false });
    expect(likes.delete).toHaveBeenCalledWith({ id: 7 });
  });

  it('비공개 글의 댓글은 남이 읽거나 쓸 수 없다', async () => {
    await expect(service.listComments(2, 11)).rejects.toThrow(NotFoundException);
    await expect(service.addComment(2, 11, { text: '안녕' })).rejects.toThrow(NotFoundException);
  });

  it('공백뿐인 댓글은 거절한다', async () => {
    await expect(service.addComment(2, 10, { text: '   ' })).rejects.toThrow(BadRequestException);
    expect(comments.save).not.toHaveBeenCalled();
  });

  it('남의 글에는 사진을 올릴 수 없고, 비공개 글의 사진은 남이 볼 수 없다', async () => {
    await expect(service.setPhoto(2, 10, Buffer.from([1]))).rejects.toThrow(NotFoundException);
    await expect(service.getPhoto(2, 11)).rejects.toThrow(NotFoundException);
  });

  it('내 글에 내가 반응하면 알림을 만들지 않는다', async () => {
    await service.toggleLike(1, 10);
    await service.sendFlame(1, 10);
    expect(notes.save).not.toHaveBeenCalled();
  });

  it('불꽃은 글쓴이에게 알림만 보낸다', async () => {
    await expect(service.sendFlame(2, 10)).resolves.toEqual({});
    expect(notes.save).toHaveBeenCalledWith(
      expect.objectContaining({ userId: 1, body: '테스터님이 내 게시물에 불꽃을 보냈어요.' }),
    );
  });

  it('남의 프로필에서는 그 사람의 공개 글만, 내 프로필에서는 비공개 글도 보인다', async () => {
    const find = jest.fn(async (_: unknown) => []);
    (posts as Record<string, unknown>).find = find;
    await service.byUser(2, 1);
    expect(JSON.stringify(find.mock.calls[0][0])).not.toContain('"userId":2');
    expect(find.mock.calls[0][0]).toMatchObject({ where: [{ visibility: '공개', userId: 1 }] });
    await service.byUser(1, 1);
    expect(find.mock.calls[1][0]).toMatchObject({ where: [{ visibility: '공개', userId: 1 }, { userId: 1 }] });
  });

  it('남의 댓글은 (내 글이 아니면) 지울 수 없다', async () => {
    (comments as Record<string, unknown>).findOneBy = jest.fn(async () => ({ id: 3, postId: 10, userId: 3 }));
    (comments as Record<string, unknown>).delete = jest.fn(async () => ({}));
    await expect(service.removeComment(2, 10, 3)).rejects.toThrow(NotFoundException); // 10번 글은 1번 사용자의 글
    await expect(service.removeComment(1, 10, 3)).resolves.toEqual({}); // 글쓴이는 자기 글의 댓글을 지울 수 있다
  });
});
