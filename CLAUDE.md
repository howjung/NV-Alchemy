# CLAUDE.md

Antifreeze 통합 프로젝트입니다. 팀 최신 코드에 내 쇼핑 앱 화면을 합친 개인 작업 공간입니다.
하위 폴더의 `backend/AGENTS.md`, `frontend/AGENTS.md`도 함께 따릅니다.
어떤 파일을 어디서 가져왔는지는 `README.md`에 있습니다.

## 반드시 지킬 규칙

- **계획 먼저:** 코드를 만들거나 바꾸기 전에 계획을 보여 주고 사용자 승인을 받습니다.
- **비밀값 보호:** `.env` 값, API 키, 비밀번호는 출력하거나 복사하지 않습니다. `.env`를 `cat`하지 않습니다.
  필요하면 변수 이름이 있는지만 확인합니다. `.env`는 사용자가 직접 만듭니다.
- **git:** 단계마다 로컬에 커밋합니다. 2026-12-10부터 `main`이 이 구조(`backend/`+`frontend/`)입니다(하우정 `howjung-final`을 합침).
  push는 일반 push만 하고 force push는 하지 않습니다. 큰 변경은 브랜치에 올려 확인받은 뒤 `main`에 합칩니다.
- **DB:** `synchronize: true`라서 테이블이 자동으로 바뀝니다. 사용자가 새로 만든 Supabase에만 연결합니다.
- **재료 폴더:** `E:\Dev\project\hap` 안의 폴더는 읽기만 합니다. 수정하거나 삭제하지 않습니다.
- **팀 기능 보존:** 팀이 만든 기능(AI 코치, 크루, 비밀번호 찾기, 알림 설정, 프로필 사진 등)은 지우지 않습니다.
- **팀 파일 서식 보존:** 팀 파일의 서식(줄바꿈·들여쓰기)을 바꾸지 않습니다. `dart format`은 폴더 전체가 아니라
  **내가 바꾼 파일에만** 돌립니다. 커밋 전에 `git diff --stat`으로 계획에 없던 파일이 바뀌지 않았는지 봅니다.
- **작업 단위:** 작업 하나씩 계획(바꿀 파일, 새 API, DB 변경) → 승인 → 구현 → 테스트 추가 → 네 가지 검사 통과 → 로컬 커밋.
- 새 화면은 `core/theme`, `core/widgets`와 쇼핑 공용 위젯(`shop_ui.dart`)을 씁니다 (물방울 테마·색 유지).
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
npm run points:grant -- <이메일> <포인트>   # 시연용 포인트 적립 (point_usage)

# frontend
cd frontend
flutter pub get
flutter run -d chrome --dart-define=API_URL=http://localhost:3000
flutter analyze
flutter test
```

바꾼 다음에는 네 가지 검사가 모두 통과하는지 확인하고 커밋합니다:
`flutter analyze`(팀 원본의 info 1건 `home_sync_test.dart:1047`만 허용), `flutter test`, `npm run build`, `npm test`.

## 진행 상황 (2026-12-09 기준, 작업 4 + 발표 전 점검 묶음 A·B + 영양 정보 + 주문·배송 알림 + 완성도 묶음 C·D·E까지)

**끝난 작업** (모두 로컬 커밋, push 안 함)

| 커밋 | 내용 |
|---|---|
| `39246d2`~`a99e910` | 통합: 팀 최신 백엔드·앱 + nv_alchemy 쇼핑 모듈, README·.env.example. 0단계 확인(DB 연결, seed, curl 흐름) 통과 |
| `b1405ee` | 상품 이미지: `product_image.dart`. imageUrl → 이름 키워드 SVG → 종류별 SVG → 아이콘 카드. CSV `이미지URL` 칸(선택) |
| `b4cf913` | 상품 사진 `assets/images/products/photos/p01~p16.jpg`(판매처 대표 이미지, 수업 발표용·상용 아님). 정사각형은 cover, 가로로 긴 사진은 contain+흰 배경. 쇼핑 탭에 출처 표시. 원본은 `frontend/assets_src/`(gitignore) |
| `7a3f580` | 상품 상세 화면 `product_detail_screen.dart`. 카드 전체 탭 → 상세, 카드에는 [장바구니 담기]만 |
| `e5518f4` | 장바구니: 공유 상태 `core/state/shop_cart.dart`(판매 중 상품 수량 합계), 빨간 배지 `CartIconButton`, 담기 알림 [장바구니 보기](`showAppToast` 선택 버튼), 하단 바 "N개 담김 · 합계 [이동하기]" |
| `495bf89` | 작업 3 포인트 사용: `point_usage` 테이블(사용 -, 환급·시연용 적립 +), 잔액 = 기록일×5 + 크루 리워드 + point_usage (`streak/point-balance.ts`). `POST /orders/:id/pay { usePoints }` 1P=1원, 초과 시 400, user 줄 잠금 + 한 트랜잭션, `order.pointsUsed`·응답 `payAmount`. 결제 화면 포인트 칸·[전액 사용]. `npm run points:grant` |
| `f2b33f6` | 작업 4 주문 상세·배송·취소: `order_detail_screen.dart`(사진·금액·포인트·주문 일시·단계). 배송 단계는 저장 없이 결제 2분 뒤 배송 중, 3분 뒤 배송 완료(`order-rules.ts`의 `SHIPPING_AFTER_MIN = 2`, `DELIVERED_AFTER_MIN = 3`, 취소 기준도 같은 상수). `GET /orders/:id`, `POST /orders/:id/cancel`(배송 중 전만, CANCELED + "주문 취소 환급" 한 트랜잭션, 구독 첫 회 주문은 409). `order.canceledAt` 추가. 목록 칩은 배송 단계 |
| `00ed6f1` | 묶음 A 첫인상: web 제목·앱 이름 Antifreeze, 설명, manifest 색(`#F3F8F7`/`#12332A`), 팀 로고(`assets_src/antifreeze_logo.png`)로 favicon·아이콘·maskable, 안드로이드 이름, 프로필 배송지·결제 수단에 "모의 결제에서는 쓰이지 않아요." |
| `3459d7f` | 묶음 B 시연 품질: 하단 탭바 최대 폭 402, 카테고리 메뉴 폭 맞춤, 사진 1280px·화질 85 + 서버 한도 5MB(413 한국어, `photo-upload.ts`), 입력 검사 오류 한 문장(`validation-error.ts`), 피드 새로고침 실패 알림, 크루 미리보기 사진 캐시, 폭 320·360·412 넘침 테스트(`screen_width_test.dart`, 앱 글꼴로 측정) |
| `373089e` | 영양 정보: CSV 선택 칸 `영양기준` → `product.nutritionBasis`(seed는 칸이 있을 때만 비교). 16개 값 입력(p16 SSG, 나머지 FatSecret, p04~p09 빈칸). 상세 "100g당 영양 정보" + 참고용 안내, 추천 이유·Gemini 상품 줄에 기준량. `PhotoUpload(maxMb)`로 `POST /ai/food` 10MB 초과 413 한국어 안내 |
| `2e45b9d` | 주문·배송 알림(`orders/order-notify.ts`, link `order/<id>`): 결제 완료·주문 취소(+환급 P)는 그 트랜잭션에서, 배송 시작·완료는 **열 때 만들기**(GET /notifications·/orders·/orders/:id), 시각은 실제 단계 시각. `order.notifiedStage`(0 기능 전 주문·1 결제·2 배송 시작·3 완료)를 조건부로 올려 중복 방지. `user.alertShop` = 팀 "배송" 스위치(끄면 만들지 않고 단계만 올림, 목록에서도 거름). 알림 종류는 link로 식단(null)·크루·쇼핑(`order/…`), 목록은 createdAt 순. 앱: 배송 아이콘(8), 누르면 주문 상세 |
| `8356335` | 밀키트 p04~p09 추정 영양 정보(지니어트·FatSecret 일반값, 영양기준 "… 추정"). 상세는 추정 안내 문구, 추천은 추정값으로 영양 특징 표현 금지(`isEstimated`, `nutritionClaims`), 수치에는 "추정" 필수 |
| `951515a` | 묶음 C 바로잡기: 추천 공유 상태 `core/state/shop_recs.dart`(쇼핑 탭·기록 AI 시트가 같은 결과, 동시 요청 1번, 식단 저장·삭제 후 `markStale` → 다음에 볼 때 1번 다시 계산, MainShell에서 `clear`). 기록 AI 시트는 서버 추천 상위 3개 → 상품 상세. 기록 탭 저장·수정·삭제 성공 알림, 삭제 확인 팝업, 오늘이 아닌 날의 빈 끼니 [+]·시트 빈 끼니 탭(`HomeMealSheet.canAddNew`)은 입력 전 안내, 미래 체중도 시트 전 안내. 목표 도달일 오늘 기준. 빈 화면: 피드 [첫 게시물 올리기], 크루 인증 글 [첫 인증하기], 크루 0개 [첫 크루 만들기](이때 [크루 생성] 숨김), 게시물 관리 [게시물 올리기] |
| `773f733` | 묶음 D 다음 행동: `core/state/meal_gap.dart`(가장 부족한 영양소, 목표의 30% 이상 남을 때만, 칼로리 다 채우면 없음, 동률은 단백질→탄수화물→지방). `home/presentation/meal_next_step.dart`: 오늘 식단 저장 직후 알림 — 부족만 [추천 보기], 크루만 [크루에 인증하기], 둘 다 [다음 할 일] 시트. [추천 보기]는 쇼핑 탭 + 카테고리 전체 + AI 추천만 보기(`ShopTab.aiOnlyRequest`), 인증은 끼니가 골라진 `SocialComposeScreen(initialMeal)`. 홈·기록 탭 모두 `MainShell._mealDone`으로 |
| `cf8547c` | 묶음 E 선호 식단: `GET /shop/recommendations`에 `diet=ready\|mealkit\|mixed`(선택, 없으면 mixed = 예전과 같음). 규칙은 선호 종류(완제품 = 식재료·간식, 밀키트 = 밀키트) +2점·종류별 한도 3, 합친 뒤 `orderByDiet`로 선호 종류를 앞으로(순서 보장), Gemini 프롬프트는 ready·mealkit일 때만 한 줄(`dietPrompt`). 앱 `core/state/food_style.dart`: 프로필 값 → diet, 기본 카테고리(밀키트 위주만 밀키트, 완제품·혼합은 전체 상품), 바꾸면 `foodStyleChanged()` → 추천 stale + 쇼핑 탭 카테고리·추천 바로 다시. [추천 보기]로 처음 열 때는 전체 + AI 추천만 보기가 우선. 선호는 기기에만 저장(DB 변경 없음) |
| `718c0de` | 정리: 앱에서 쓰지 않는 코드·경로·이미지 삭제(아래 "정리한 목록") |
| `83e2cf6` | 정리 뒤 수정: 프로필 "배송지 관리"·"결제 수단" 메뉴 숨김(화면·`address`·`payment` 경로는 남김). 기록 탭 식단 상세에서 음식 이름 고치기(비우면 [저장] 비활성, `PrimaryButton.onPressed`를 nullable로). `core/state/crew_refresh.dart`(`requestCrewRefresh`): 소셜 탭 밖(`certifyMeal`)에서 크루 인증하면 소셜 탭이 `_loadCrew()`로 연속 인증 수·리워드·인증 글을 바로 다시 받음. `test/cleanup_fix_test.dart` |

테스트 개수: flutter 265개(정리하며 예전 쇼핑 테스트 10개 지우고 수정 테스트 4개 추가), npm 167개.

## 정리한 목록 (2026-12-09, 앱에서 쓰지 않는 코드)

사용자가 이 정리 작업에 한해 "팀 파일 보존" 예외를 허락했습니다. 근거는 `lib/`·`test/` 전체 검색 결과(사용처 0건)입니다.
되살려야 하면 git 기록에서 꺼냅니다.

- **예전 가짜 쇼핑 화면:** `lib/features/shopping/` 폴더 전체(`shopping_tab.dart`, `shopping_screens.dart`),
  `test/shopping_tab_test.dart`(테스트 10개), `assets/images/shop_0~4.svg`(5개)
- **앱에서 열지 않던 경로 13개:** 예전 쇼핑 `shopping`, `cart`, `checkout`, `orderComplete`와 `notifications`, `emptyNotifications`,
  `records`, `postUpload`, `socialFeed`, `profile`, `bodyMetrics`, `aiSettings`, `account`.
  화면은 탭·`MaterialPageRoute`로 그대로 열린다. 웹 주소창에 이 주소를 직접 치는 것만 안 된다
- **경로 표에서만 쓰던 감싸기 화면:** `records/presentation/records_screens.dart`(`RecordsScreen`),
  `social_screens.dart`의 `PostUploadScreen`·`SocialFeedScreen`, `profile_screens.dart`의 `ProfileScreen`·`BodyMetricsScreen`·`AiSettingsScreen`·`AccountScreen`
- **쓰지 않던 인자:** `NotificationsScreen.empty`(빈 알림 경로만 씀), `ProfileTab.onOrders`(넘기는 곳 없음)
- **이미지:** `assets/images/antifreeze_logo.png`(참조 0건. web 아이콘 원본은 `assets_src/antifreeze_logo.png`)
- **남긴 것:** `crew`·`crewExplore` 경로(알림 링크가 씀), `address`·`payment` 경로와 `AddressScreen`·`PaymentScreen`
  (배송지·결제 수단 메뉴를 숨긴 뒤 다시 켤 때 쓰는 입구), 패턴으로 쓰는 이미지(`home_mascot_missed$stage` 등)
- **확인했지만 없던 것:** 게시물 작성의 영상 업로드 선택지(사진 선택은 모두 `pickImage`만 씀)

**남은 작업** (각각 계획부터 보여 주고 승인받기)

1. **Render 배포.** 발표 전 점검에서 남긴 배포 항목을 함께: 웹 빌드에 `--dart-define=API_URL=...`, 백엔드 빌드·시작 명령과
   `NODE_VERSION=22`·환경변수, 프론트 배포 방식(로컬 빌드 vs Render에서 Flutter 설치), 배포 DB에 seed·시연 포인트, 발표 전 서버 깨우기.
