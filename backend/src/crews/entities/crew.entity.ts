import { Column, CreateDateColumn, Entity, PrimaryGeneratedColumn } from 'typeorm';

// 발표자료의 Crew(crew_id, crew_name, max_members)에 PRD가 요구하는 목표·소개를 더했다
@Entity()
export class Crew {
  @PrimaryGeneratedColumn()
  id: number;

  @Column()
  name: string;

  @Column({ default: '' })
  goal: string; // 예: 5kg 감량

  @Column({ default: '' })
  intro: string; // 한 줄 소개

  @Column({ default: 5 })
  maxMembers: number; // 2~20명

  @CreateDateColumn()
  createdAt: Date;
}
