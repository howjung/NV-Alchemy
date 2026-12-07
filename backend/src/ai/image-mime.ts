// 올린 쪽이 보낸 Content-Type은 믿지 않고, 파일 앞부분의 형식 표식으로 JPG/PNG를 가린다
export function imageMime(buffer: Buffer): 'image/jpeg' | 'image/png' | null {
  if (buffer.subarray(0, 3).equals(Buffer.from([0xff, 0xd8, 0xff]))) return 'image/jpeg';
  if (buffer.subarray(0, 4).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47]))) return 'image/png';
  return null;
}
