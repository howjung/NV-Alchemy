import { Body, Controller, Delete, Get, Param, ParseIntPipe, Patch, Post } from '@nestjs/common';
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

  @Post()
  create(@UserId() userId: number, @Body() dto: CreatePostDto) {
    return this.posts.create(userId, dto);
  }

  @Patch(':id')
  update(@UserId() userId: number, @Param('id', ParseIntPipe) id: number, @Body() dto: UpdatePostDto) {
    return this.posts.update(userId, id, dto);
  }

  @Delete(':id')
  remove(@UserId() userId: number, @Param('id', ParseIntPipe) id: number) {
    return this.posts.remove(userId, id);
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
}
