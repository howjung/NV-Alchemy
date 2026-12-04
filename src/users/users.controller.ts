import {
  BadRequestException, Body, Controller, Delete, Get, Param, ParseIntPipe, Patch, Put, StreamableFile,
  UploadedFile, UseInterceptors,
} from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { imageMime } from '../ai/image-mime';
import { UserId } from '../auth/user-id.decorator';
import { ChangePasswordDto, DeleteAccountDto } from './dto/change-password.dto';
import { UpdateProfileDto } from './dto/update-profile.dto';
import { UsersService } from './users.service';

// 내 정보는 users/me, 다른 사람은 공개 프로필(닉네임·사진·크루)만 users/:id로 본다.
@Controller('users/me')
export class UsersController {
  constructor(private readonly users: UsersService) {}

  @Get()
  findMe(@UserId() userId: number) {
    return this.users.findMe(userId);
  }

  @Patch()
  update(@UserId() userId: number, @Body() dto: UpdateProfileDto) {
    return this.users.updateMe(userId, dto);
  }

  @Patch('password')
  changePassword(@UserId() userId: number, @Body() dto: ChangePasswordDto) {
    return this.users.changePassword(userId, dto);
  }

  @Delete()
  async remove(@UserId() userId: number, @Body() dto: DeleteAccountDto) {
    await this.users.checkPassword(userId, dto.password); // 비밀번호가 맞아야 지운다
    return this.users.remove(userId);
  }

  // 프로필 사진. multipart의 image 칸, 50MB를 넘으면 multer가 413으로 거절(우리 팀만 쓰므로 원본도 받는다)
  @Put('photo')
  @UseInterceptors(FileInterceptor('image', { limits: { fileSize: 50 * 1024 * 1024 } }))
  setPhoto(@UserId() userId: number, @UploadedFile() image?: { buffer: Buffer }) {
    if (!image) throw new BadRequestException('사진을 올려 주세요.');
    if (!imageMime(image.buffer)) throw new BadRequestException('JPG 또는 PNG 사진만 올릴 수 있어요.');
    return this.users.setPhoto(userId, image.buffer);
  }
}

// 다른 사람의 공개 프로필. 로그인한 사람이면 누구나 볼 수 있다(게시물은 /posts/users/:id)
@Controller('users')
export class ProfilesController {
  constructor(private readonly users: UsersService) {}

  @Get(':id')
  profile(@Param('id', ParseIntPipe) id: number) {
    return this.users.profile(id);
  }

  @Get(':id/photo')
  async photo(@Param('id', ParseIntPipe) id: number) {
    const photo = await this.users.photo(id);
    return new StreamableFile(photo, { type: imageMime(photo) ?? 'image/jpeg' });
  }
}
