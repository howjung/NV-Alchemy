# CLAUDE.md

팀 프로젝트를 ZIP으로 받아 개인 노트북에서만 수정·추가하는 작업 공간이다 (git 저장소 아님).
하위 폴더의 AGENTS.md(`backend/AGENTS.md`, `frontend/flutter_apps/AGENTS.md`)도 함께 따른다.

## 반드시 지킬 규칙

- **git**: git 명령어는 사용자가 요청할 때만 사용한다. git 저장소를 만들지 않는다.
- **비밀값 보호**: `.env` 파일 내용, API 키, DB 비밀번호 값은 절대 출력하거나 외부로 내보내지 않는다.
  (`.env`를 `cat`하지 말 것. 필요하면 변수 이름 존재 여부만 확인한다.)
- **계획 먼저**: 코드를 수정하기 전에 계획을 보여주고 사용자 승인을 받는다.

## 프로젝트 구조

```
Flutter → NestJS (지금 localhost:3000, 나중에 Render) → Supabase PostgreSQL
                                                   └→ Gemini API
```

- `frontend/flutter_apps/`: Flutter 앱. DB에 직접 접속하지 않고 NestJS API만 호출한다.
  서버 주소는 `--dart-define=API_URL=...`로 넣는다 (기본값 `http://localhost:3000`, `lib/core/api/auth_api.dart`).
- `backend/`: NestJS + TypeORM 서버. PostgreSQL과 Gemini API에 접속한다.
  - 진입점 `src/main.ts` (`PORT`, 기본 3000), 루트 모듈 `src/app.module.ts`
  - 전역 `AuthGuard`: `@Public()`이 없는 API는 로그인(JWT) 필요
- DB: 사용자의 Supabase 프로젝트 PostgreSQL만 사용한다 (Supabase Auth/Storage는 쓰지 않음).
  TypeORM `synchronize: true`로 entity에 맞춰 테이블을 자동 생성한다.
- 배포: 나중에 사용자의 Render에 NestJS를 올릴 예정. 지금은 로컬에서 실행.

## backend 환경변수 (`backend/.env`, 값 출력 금지)

| 이름 | 용도 |
|---|---|
| `DATABASE_URL` | Supabase PostgreSQL 연결 문자열 |
| `JWT_SECRET` | 로그인 토큰 서명 키 |
| `GEMINI_API_KEY` | Gemini API 키 |
| `PORT` | 서버 포트 (기본 3000) |

이름 목록은 `backend/.env.example`에 둔다.

## 자주 쓰는 명령

```bash
# backend
cd backend
npm install
npm run build
npm run start:dev      # 개발 서버 (watch)
npm test               # 단위 테스트

# frontend
cd frontend/flutter_apps
flutter run --dart-define=API_URL=http://localhost:3000
```
