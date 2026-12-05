# shopping/ — 쇼핑 기능 작업본

이 폴더는 **팀 저장소보다 이전 버전의 ZIP**을 기준으로 쇼핑 기능을 만든 **별도 작업본**이다.
팀의 `flutter_apps/`나 백엔드 브랜치(`howjung-backend` 등)를 덮어쓰지 않으려고 따로 두었다.
나중에 팀 코드에 합칠 때는 아래 "팀 flutter_apps/에 합칠 때 확인할 점"을 본다.

```
shopping/
├─ backend/                 NestJS + TypeORM 서버 (쇼핑·장바구니·주문·구독 API 추가)
├─ frontend/flutter_apps/   Flutter 앱 (쇼핑 탭과 결제·구독 화면 추가)
└─ CLAUDE.md                이 작업본에서 쓴 작업 규칙
```

## 추가한 기능

| 기능 | 내용 |
| --- | --- |
| AI 추천 상품 | 등록된 상품(`product`) 중 오늘 먹은 식단과 목표 칼로리·영양소에 맞는 상품을 Gemini가 골라 이유와 함께 보여 준다. 목표는 앱이 보낸 값을 쓴다. |
| 장바구니 | 담기·수량 변경·삭제(상품 30종, 한 상품 99개까지). 쇼핑 탭 장바구니 아이콘 배지와 하단 장바구니 바. |
| 모의 결제 | [앱에서 구매] 또는 장바구니 [결제하기] → 결제 확인 → 결제 완료. **실제로 돈이 빠져나가지 않는다.** 금액은 서버가 등록 가격으로 다시 계산하고, 판매가 끝난 상품·남의 주문·이중 결제는 막는다. 장바구니에서 산 상품은 결제 후 장바구니에서 빠진다. |
| 데모 구독 | 카드의 [정기 구독 (데모)] → 주기(1주/2주/4주)·수량 선택 → **첫 회만 모의 결제**. 이후 자동 결제는 일어나지 않고, 다음 결제일도 보여 주지 않는다. 같은 상품 중복 구독은 막는다. |
| 주문·구독 내역 | 프로필 "주문 · 구독 내역" 화면. 결제된 주문과 구독 목록, 진행 중인 구독의 [구독 해지]. |
| 회원 탈퇴 | 진행 중인 구독이 서버에 있을 때만 "정기 구독 해지" 안내를 보여 주고, 탈퇴하면 장바구니·주문·구독 기록도 함께 지운다. |

카드 번호, 결제 수단, 배송지 입력 화면은 만들지 않았다. 등록하지 않은 가격·할인·배송비·별점은 보여 주지 않는다.

### API (모두 로그인 필요)

| 메서드 | 경로 | 설명 |
| --- | --- | --- |
| GET | `/shop/products` | 판매 중인 상품 목록 |
| GET | `/shop/recommendations?calories=…` | AI 추천 상품 |
| GET · POST | `/cart` | 장바구니 보기 · 담기 |
| PATCH · DELETE | `/cart/:id` | 수량 변경 · 빼기 |
| POST | `/orders` | 주문 만들기 (`items`, `fromCart`; 금액은 서버 계산) |
| POST | `/orders/:id/pay` | 모의 결제 (READY → PAID) |
| GET | `/orders` | 결제된 주문 내역 |
| POST | `/subscriptions` | 데모 구독 시작 (첫 회 주문 + 모의 결제) |
| GET | `/subscriptions` | 구독 목록 |
| POST | `/subscriptions/:id/cancel` | 구독 해지 |

## 새 테이블

TypeORM `synchronize: true`라서 서버를 켜면 자동으로 만들어진다. 기존 팀 entity는 고치지 않았다.

| 테이블 | 내용 |
| --- | --- |
| `product` | 판매 상품 (이름, 종류, 가격, 판매처, 상품 URL(고유), 칼로리·탄수화물·단백질·지방(선택), 판매 여부 `isActive`) |
| `cart_item` | 장바구니 (사용자 + 상품은 한 줄만, 수량) |
| `order` | 주문 (주문 이름, 금액, 장바구니 주문 여부, 상태 `READY`/`PAID`/`CANCELED`, 결제 시각) |
| `order_item` | 주문 상품 (주문 당시 상품 이름·가격·수량, 주문이 지워지면 함께 삭제) |
| `subscription` | 데모 구독 (상품, 가격, 수량, 주기 `1주`/`2주`/`4주`, 상태 `ACTIVE`/`CANCELED`, 첫 회 주문 id, 해지 시각) |

## 필요한 .env 변수

`backend/.env.example`을 `backend/.env`로 복사하고 값을 채운다. **`.env`는 절대 커밋하지 않는다.**

| 이름 | 용도 |
| --- | --- |
| `DATABASE_URL` | Supabase PostgreSQL 연결 문자열 |
| `JWT_SECRET` | 로그인 토큰 서명 키 |
| `GEMINI_API_KEY` | Gemini API 키 (AI 추천) |
| `PORT` | 서버 포트 (기본 3000) |

## 실행 방법

### 1. 백엔드

```bash
cd shopping/backend
npm install
cp .env.example .env      # 값 채우기
npm run start:dev         # http://localhost:3000, 테이블 자동 생성
npm test                  # 단위 테스트
```

### 2. 상품 넣기 (products.csv seed)

```bash
cd shopping/backend
npm run seed:products                 # 기본 data/products.csv
npm run seed:products -- 다른파일.csv  # 다른 CSV
```

- CSV 머리글: `이름,종류,가격,판매처,상품URL,칼로리,탄수화물,단백질,지방` (영양 정보는 비워도 된다)
- 같은 `상품URL`이 있으면 CSV 값으로 갱신하고, CSV에서 빠진 상품은 지우지 않고 판매 중지(`isActive=false`)로 바꾼다.
- 서버와 같은 `.env`로 DB에 연결한다.

### 3. 프론트엔드

```bash
cd shopping/frontend/flutter_apps
flutter pub get
flutter run -d chrome --dart-define=API_URL=http://localhost:3000
flutter analyze
flutter test
```

## 고친 버그

- **회원가입 약관 화면 [다음] 버튼 타입 오류** (`lib/features/auth/presentation/auth_screens.dart`의 `_next`)
  - 증상: [다음]을 눌러도 프로필 정보 화면으로 넘어가지 않았다. 그래서 가입이 끝나지 않았다.
  - 원인: routes 표로 만든 화면은 `MaterialPageRoute<dynamic>`인데 `pushNamed<String>`으로 열어서
    `type 'MaterialPageRoute<dynamic>' is not a subtype of type 'Route<String?>?'` 형 변환 오류가 났다.
  - 수정: 타입 없이 열고 돌아온 값이 문자열일 때만 안내를 띄운다. 화면을 열지 못하면 조용히 멈추지 않고 안내한다.
  - 테스트: `test/sign_up_next_test.dart`
  - 참고: 팀 `flutter_apps/`의 최신 코드에도 같은 원인의 수정(`Object?`로 받기)이 이미 들어가 있다. 합칠 때는 팀 쪽 코드를 기준으로 하면 된다.

## 팀 flutter_apps/에 합칠 때 확인할 점

이 작업본은 팀 저장소보다 **이전 ZIP**에서 시작했다. 팀 `flutter_apps/`(main·shoping 브랜치 기준)와 비교하면
**37개 파일이 서로 다르다** (소스·설정 29개 + 플랫폼 자동 생성 파일 8개).
`frontend/flutter_apps/`를 그대로 덮어쓰면 **팀의 최신 작업(크루, AI 코치 채팅, 아바타 등)이 사라진다.**

권장 순서:

1. 팀 `flutter_apps/`를 기준으로 두고, **쇼핑 전용 새 파일만 먼저 가져온다** (아래 "이 작업본에만 있는 파일").
2. "양쪽에서 다른 파일"은 덮어쓰지 말고 쇼핑 관련 부분만 골라 옮긴다. 특히:
   - `core/navigation/app_routes.dart`: `orderHistory`(`/shop/orders`) 경로 추가, 예전 `/orders` 제거
   - `features/home/presentation/home_screens.dart`: 쇼핑 탭을 `ShopTab(active:, todayMeals:)`로 연결
   - `features/profile/presentation/profile_tab.dart`: "주문 · 구독 내역" 줄, 탈퇴 화면의 구독 확인·문구
   - `core/state/user_data.dart`: 앱에 저장하던 `hasSubscription` 제거
   - `features/shopping/presentation/shopping_tab.dart`: `hasSubscription` 한 줄만 제거
   - `pubspec.yaml`: `url_launcher`(상품 페이지 열기)를 추가했고, 테스트용으로
     `url_launcher_platform_interface`, `plugin_platform_interface`를 dev_dependencies에 추가했다
3. 공용 파일(`app_routes.dart` 등)과 다른 담당 영역(프로필·홈)은 COLLAB.md 규칙대로 **담당자에게 먼저 알린다.**
4. 합친 뒤 `flutter analyze`(이슈 없음)와 `flutter test`(모두 통과)를 확인한다.
5. 백엔드도 이 작업본은 팀 백엔드 브랜치보다 이전 코드에서 시작했다.
   `cart/`, `orders/`, `subscriptions/`, `shop/`, `scripts/seed-products.ts` 폴더와 `app.module.ts` 등록,
   `users/users.service.ts`의 탈퇴 삭제 부분을 팀 백엔드에 옮기는 방식으로 합친다.

### 양쪽에서 다른 파일 (소스·설정 29개)

```
lib/app/antifreeze_app.dart
lib/core/api/auth_api.dart
lib/core/api/record_api.dart
lib/core/navigation/app_routes.dart
lib/core/state/my_posts.dart
lib/core/state/user_data.dart
lib/features/auth/presentation/auth_screens.dart
lib/features/home/presentation/home_detail_screens.dart
lib/features/home/presentation/home_meal_sheet.dart
lib/features/home/presentation/home_screens.dart
lib/features/onboarding/presentation/onboarding_screens.dart
lib/features/profile/presentation/profile_tab.dart
lib/features/profile/presentation/profile_text.dart
lib/features/records/presentation/records_tab.dart
lib/features/shopping/presentation/shopping_tab.dart
lib/features/social/presentation/crew_post_card.dart
lib/features/social/presentation/post_detail_screen.dart
lib/features/social/presentation/post_moderation.dart
lib/features/social/presentation/post_photo.dart
lib/features/social/presentation/social_tab.dart
pubspec.lock
pubspec.yaml
test/auth_api_test.dart
test/auth_flow_test.dart
test/home_sync_test.dart
test/profile_tab_test.dart
test/shopping_tab_test.dart
test/social_flow_test.dart
test/user_data_test.dart
```

플랫폼 자동 생성 파일 8개(`android/app/src/main/AndroidManifest.xml`, `linux/flutter/generated_*` 3개,
`windows/flutter/generated_*` 3개, `macos/Flutter/GeneratedPluginRegistrant.swift`)는 `flutter pub get`이 다시 만든다.

### 이 작업본에만 있는 파일 (쇼핑 기능)

```
lib/core/api/shop_api.dart
lib/features/shop/                 (shop_tab, shop_ui, checkout_screens, subscribe_screen, order_history_screen)
test/shop_tab_test.dart
test/shop_checkout_test.dart
test/shop_subscribe_test.dart
test/order_history_test.dart
test/sign_up_next_test.dart
```

### 팀 flutter_apps/에만 있는 파일 (이 작업본에는 없음, 지우지 말 것)

```
lib/core/api/crew_api.dart
lib/core/state/avatars.dart
lib/features/home/presentation/ai_chat_screen.dart
lib/features/social/presentation/crew_preview_screen.dart
lib/features/social/presentation/user_avatar.dart
lib/features/social/presentation/user_profile_screen.dart
test/ai_chat_test.dart
test/post_like_lock_test.dart
```
