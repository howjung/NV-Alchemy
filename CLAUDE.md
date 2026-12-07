# CLAUDE.md

Antifreeze 통합 프로젝트입니다. 팀 최신 코드에 내 쇼핑 앱 화면을 합친 개인 작업 공간입니다.
하위 폴더의 `backend/AGENTS.md`, `frontend/AGENTS.md`도 함께 따릅니다.
어떤 파일을 어디서 가져왔는지는 `README.md`에 있습니다.

## 반드시 지킬 규칙

- **계획 먼저:** 코드를 만들거나 바꾸기 전에 계획을 보여 주고 사용자 승인을 받습니다.
- **비밀값 보호:** `.env` 값, API 키, 비밀번호는 출력하거나 복사하지 않습니다. `.env`를 `cat`하지 않습니다.
  필요하면 변수 이름이 있는지만 확인합니다. `.env`는 사용자가 직접 만듭니다.
- **git:** 이 폴더의 로컬 git에만 단계마다 커밋합니다. `git push`는 하지 않습니다.
- **DB:** `synchronize: true`라서 테이블이 자동으로 바뀝니다. 사용자가 새로 만든 Supabase에만 연결합니다.
- **재료 폴더:** `E:\Dev\project\hap` 안의 폴더는 읽기만 합니다. 수정하거나 삭제하지 않습니다.
- **팀 기능 보존:** 팀이 만든 기능(AI 코치, 크루, 비밀번호 찾기, 알림 설정, 프로필 사진 등)은 지우지 않습니다.
- 설명은 한국어로 합니다.

## 구조

```
antifreeze_final/
├── frontend/   Flutter 앱 (패키지 이름 capstone)
│   ├── lib/core/api/        서버 호출 (auth_api의 send, getBytes, apiClient / shop_api / record_api / crew_api)
│   ├── lib/core/navigation/ app_routes.dart (이름 있는 경로 표)
│   ├── lib/core/state/      앱 상태 (user_data, body_metrics, my_posts, avatars 등)
│   ├── lib/core/theme, widgets  공통 테마·위젯
│   └── lib/features/        auth, onboarding, home(AI 코치 포함), records, social(크루), shop(쇼핑), profile
│                            shopping/은 예전 가짜 쇼핑 화면 (연결 끊김, 파일만 보존)
└── backend/    NestJS + TypeORM
    ├── src/main.ts          PORT(기본 3000), TZ=UTC, 전역 ValidationPipe, CORS
    ├── src/app.module.ts    루트 모듈, DATABASE_URL, synchronize: true
    └── src/<모듈>/          ai, auth, cart, crews, foods, inquiries, meals, notices, notifications,
                             orders, posts, shop, streak, subscriptions, users, weights
```

- 앱은 DB에 직접 접속하지 않고 NestJS API만 부릅니다. 서버 주소는 `--dart-define=API_URL=...`로 넣습니다.
- 전역 `AuthGuard`가 있어서 `@Public()`이 없는 API는 로그인(JWT)이 필요합니다.
- 쇼핑 결제는 **모의 결제**입니다. 금액은 서버가 등록 가격으로 다시 계산합니다. 구독은 첫 회만 모의 결제합니다.

## 환경변수 (`backend/.env`, 값 출력 금지)

이름과 설명은 `backend/.env.example`에 있습니다.
필수는 `DATABASE_URL`, `JWT_SECRET`이고, 선택은 `GEMINI_API_KEY`, `PORT`, `RESEND_API_KEY`, `MAIL_FROM`입니다.

## 자주 쓰는 명령

```bash
# backend
cd backend
npm install
npm run build
npm run start:dev          # 개발 서버
npm test                   # 단위 테스트 (Jest)
npm run seed:products      # data/products.csv를 product 테이블에 넣기

# frontend
cd frontend
flutter pub get
flutter run -d chrome --dart-define=API_URL=http://localhost:3000
flutter analyze
flutter test
```

바꾼 다음에는 `npm test`, `flutter analyze`, `flutter test`가 모두 통과하는지 확인하고 커밋합니다.
