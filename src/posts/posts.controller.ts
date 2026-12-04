import {
  BadRequestException, Body, Controller, Delete, Get, Param, ParseIntPipe, Patch, Post, Put,
  StreamableFile, UploadedFile, UseInterceptors,
} from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { imageMime } from '../ai/image-mime';
import { UserId } from '../auth/user-id.decorator';
import { CreateCommentDto, CreatePostDto, UpdatePostDto } from './dto/post.dto';
import { PostsService } from './posts.service';

@Controller('posts')
export class PostsController {
  constructor(private readonly posts: PostsService) {}

  @Get() // 피드: 공개 글 + 내 글 (로그인 필요)
  list(@UserId() userId: number) {
    return this.posts.list(userId);
  }

  @Get('crew') // 내 크루의 인증 글 피드. ':id' 경로보다 먼저 선언한다
  crewFeed(@UserId() userId: number) {
    return this.posts.crewFeed(userId);
  }

  @Get('users/:userId') // 한 사람의 게시물(프로필 화면). ':id' 경로보다 먼저 선언한다
  byUser(@UserId() userId: number, @Param('userId', ParseIntPipe) authorId: number) {
    return this.posts.byUser(userId, authorId);
  }

  @Post()
  create(@UserId() userId: number, @Body() dto: CreatePostDto) {
    return this.posts.create(userId, dto);
  }

  @Patch(':id')
  update(@UserId() userId: number, @Param('id', ParseIntPipe) id: number, @Body() dto: UpdatePostDto) {
    return this.posts.update(userId, id, dto);
  }

  // 사진 올리기(내 글만). multipart의 image 칸, 50MB를 넘으면 multer가 413으로 거절(우리 팀만 쓰므로 원본도 받는다)
  @Put(':id/photo')
  @UseInterceptors(FileInterceptor('image', { limits: { fileSize: 50 * 1024 * 1024 } }))
  setPhoto(
    @UserId() userId: number,
    @Param('id', ParseIntPipe) id: number,
    @UploadedFile() image?: { buffer: Buffer },
  ) {
    if (!image) throw new BadRequestException('사진을 올려 주세요.');
    if (!imageMime(image.buffer)) throw new BadRequestException('JPG 또는 PNG 사진만 올릴 수 있어요.');
    return this.posts.setPhoto(userId, id, image.buffer);
  }

  @Get(':id/photo')
  async photo(@UserId() userId: number, @Param('id', ParseIntPipe) id: number) {
    const photo = await this.posts.getPhoto(userId, id);
    return new StreamableFile(photo, { type: imageMime(photo) ?? 'image/jpeg' });
  }

  @Delete(':id')
  remove(@UserId() userId: number, @Param('id', ParseIntPipe) id: number) {
    return this.posts.remove(userId, id);
  }

  @Post(':id/flame') // 불꽃 보내기: 글쓴이에게 알림만 간다
  flame(@UserId() userId: number, @Param('id', ParseIntPipe) id: number) {
    return this.posts.sendFlame(userId, id);
  }

  @Post(':id/like') // 좋아요 토글
  like(@UserId() userId: number, @Param('id', ParseIntPipe) id: number) {
    return this.posts.toggleLike(userId, id);
  }

  @Get(':id/comments')
  comments(@UserId() userId: number, @Param('id', ParseIntPipe) id: number) {
    return this.posts.listComments(userId, id);
  }

  @Post(':id/comments')
  addComment(@UserId() userId: number, @Param('id', ParseIntPipe) id: number, @Body() dto: CreateCommentDto) {
    return this.posts.addComment(userId, id, dto);
  }

  @Delete(':id/comments/:commentId') // 내 댓글 또는 내 글의 댓글만
  removeComment(
    @UserId() userId: number,
    @Param('id', ParseIntPipe) id: number,
    @Param('commentId', ParseIntPipe) commentId: number,
  ) {
    return this.posts.removeComment(userId, id, commentId);
  }
}
