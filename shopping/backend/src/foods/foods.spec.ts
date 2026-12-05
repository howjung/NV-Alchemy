import { jest } from '@jest/globals';
import { FoodsService } from './foods.service';

describe('음식 검색', () => {
  const find = jest.fn(async (_options: unknown) => []);
  const service = new FoodsService({ find } as never);

  it('이름에 검색어가 들어간 것을 이름순 20개까지 찾는다', async () => {
    await service.search('김치');
    const options = find.mock.calls[0][0] as { where: { name: { _value: string } }; order: unknown; take: number };
    expect(options.where.name._value).toBe('%김치%');
    expect(options).toMatchObject({ order: { name: 'ASC' }, take: 20 });
  });
});
