# Antifreeze 통합 프로젝트 (antifreeze_final)

다이어트 식단 기록 앱 Antifreeze입니다. 팀 최신 코드(2026-12-07에 받은 ZIP)를 기준으로 하고,
내 작업본(`nv_alchemy`)의 쇼핑 앱 화면을 끼워 넣었습니다.

```
Flutter 앱 (frontend) ──HTTP──▶ NestJS 서버 (backend) ──▶ Supabase PostgreSQL
                                                     └──▶ Gemini API (사진 분석·AI 한마디·AI 코치·상품 추천)
```

## 폴더 구조

```
antifreeze_final/
├── frontend/   Flutter 앱 (pubspec.yaml이 바로 여기 있음)
├── backend/    NestJS + TypeORM 서버 (package.json이 바로 여기 있음)
├── README.md   이 문서
├── CLAUDE.md   구조와 작업 규칙
└── .gitignore
```

## 실행 방법

필요한 도구: Node.js 20.19 이상(확인한 버전 v26.13.0), Flutter 3.47 이상(확인한 버전 3.47.2).

### 1. 백엔드

```bash
cd backend
npm install
cp .env.example .env       # 값을 직접 채운다 (변수 설명은 .env.example 주석)
npm run start:dev          # http://localhost:3000
```

- **주의:** `synchronize: true`라서 서버가 켜질 때 연결된 DB의 테이블을 entity에 맞춰 만들고 바꿉니다.
  **새로 만든 내 Supabase 프로젝트에만** 연결하세요. 팀 DB에 연결하면 안 됩니다.
- 필수 변수는 `DATABASE_URL`, `JWT_SECRET` 두 개입니다.
- `RESEND_API_KEY`와 `MAIL_FROM`이 없어도 서버는 켜집니다. 비밀번호 찾기 메일을 보내지 않고, 재설정 코드를 서버 로그에 남깁니다.
- `GEMINI_API_KEY`가 없어도 서버는 켜집니다. 사진 분석과 AI 코치는 503 오류가 나고, AI 한마디와 상품 추천은 규칙 기반 결과로 대신합니다.

상품 데이터 넣기 (products.csv seed):

```bash
cd backend
npm run seed:products                  # 기본 파일 data/products.csv (16개 상품)
npm run seed:products -- 다른파일.csv   # 다른 CSV
```

- CSV 머리글: `이름,종류,가격,판매처,상품URL,칼로리,탄수화물,단백질,지방,이미지URL,영양기준` (영양 정보 칸과 이미지 칸은 비워도 됩니다)
- `이미지URL`은 없어도 되는 칸입니다. 값은 앱에 넣은 파일 경로(`assets/images/products/salad.svg`)나 `https://` 주소만 받고,
  다른 값은 경고를 남기고 비웁니다. 칸 자체가 없는 CSV로 seed하면 DB의 이미지 값은 그대로 둡니다. 지금 CSV에는 상품 순서대로 `assets/images/products/photos/p01.jpg`~`p16.jpg`가 들어 있습니다.
- `영양기준`도 없어도 되는 칸입니다. 영양 값의 기준량(예: `100g당`, `1팩(421g)당`)을 적으면 상품 상세에 "100g당 영양 정보"처럼 나오고,
  쇼핑 추천 이유와 Gemini에 보내는 상품 줄에도 붙습니다. 칸 자체가 없는 CSV로 seed하면 DB 값은 그대로 둡니다.
- 같은 `상품URL`이 있으면 CSV 값으로 갱신합니다. CSV에서 빠진 상품은 지우지 않고 판매 중지(`isActive=false`)로 바꿉니다.

테스트:

```bash
npm run build
npm test                   # 22개 묶음, 141개 테스트
```

### 2. 프론트엔드

```bash
cd frontend
flutter pub get
flutter run -d chrome --dart-define=API_URL=http://localhost:3000
flutter analyze
flutter test               # 226개 테스트
```

`API_URL`을 넣지 않으면 기본값은 `http://localhost:3000`입니다 (`lib/core/api/auth_api.dart`).

## 포인트

잔액은 DB에 따로 저장하지 않고 `GET /points`를 부를 때마다 더합니다 (`backend/src/streak/point-balance.ts`).

```
잔액 = 식단 기록한 날 수 × 5P (record_day) + 크루 리워드 (crew_reward) + 사용·환급·시연용 적립 (point_usage)
```

**결제할 때 포인트 사용** (`POST /orders/:id/pay { usePoints }`)

- 1P = 1원, 1P 단위, 최소 사용 금액은 없습니다. 보유 포인트와 상품 금액을 넘으면 서버가 400으로 거절합니다.
- 서버가 최종 결제 금액(`payAmount` = 상품 금액 − `pointsUsed`)을 계산합니다. 결제와 포인트 차감은
  한 트랜잭션에서 처리하고, 같은 사람의 포인트 결제는 `user` 줄을 잠가서 하나씩 처리합니다.
- 차감 내역은 `point_usage`에 `-금액 / "주문 결제 사용"`으로 남고, 앱의 포인트 내역에도 나옵니다.
- 주문을 취소하면 쓴 포인트를 `point_usage`에 `+금액 / "주문 취소 환급"`으로 돌려줍니다 (아래 "주문 상세").
- 구독 첫 회 결제에서는 포인트를 쓰지 않습니다.

**시연용 포인트 넣기** (API로는 열지 않고 명령으로만):

```bash
cd backend
npm run points:grant -- smoke.final@example.com 3000
```

- 가입한 이메일과 1~1,000,000 사이의 정수를 받습니다. `point_usage`에 `+포인트 / "시연용 적립"` 한 줄을 넣고 지금 잔액을 보여 줍니다.
- `.env`의 `DATABASE_URL`로 연결합니다 (`seed:products`와 같은 방식).

## 주문 상세 · 배송 단계 · 취소

주문 · 구독 내역에서 주문을 누르면 주문 상세(`order_detail_screen.dart`)가 열립니다.
상품(사진), 상품 금액, 사용 포인트, 최종 결제 금액, 주문 일시, 배송 단계를 보여 줍니다.

**모의 배송 단계** (저장하지 않고 결제 시각으로 계산, `backend/src/orders/order-rules.ts`)

| 단계 | 시각 |
|---|---|
| 주문 완료 | 결제 시각 |
| 배송 중 | 결제 2분 뒤 (`SHIPPING_AFTER_MIN = 2`) |
| 배송 완료 | 결제 3분 뒤 (`DELIVERED_AFTER_MIN = 3`, 배송 중에서 1분 뒤) |

- 서버가 `shippingAt`, `deliveredAt`을 응답에 넣고, 앱은 지금 시각과 비교해서 단계를 보여 줍니다.
  상세 화면을 열어 두면 다음 단계 시각에 화면이 저절로 바뀝니다. 목록의 칩도 배송 단계를 보여 줍니다.
- 시연할 때는 결제하고 2분 안에 상세 화면에서 취소를 보여 주고, 미리 결제해 둔 주문(3분 지남)으로 "배송 완료"를 보여 주면 됩니다.

**주문 취소** (`POST /orders/:id/cancel`)

- 배송 중 전(결제 2분 미만, 1분 59초까지)까지만 됩니다. 취소 기준도 `SHIPPING_AFTER_MIN`으로 계산해서 배송 단계와 항상 같이 움직입니다. 앱은 확인 팝업을 먼저 띄웁니다.
- 상태 변경(`CANCELED`, `canceledAt`)과 포인트 환급(`+pointsUsed / "주문 취소 환급"`)은 한 트랜잭션입니다.
  조건을 건 UPDATE라서 두 번 눌러도 한 번만 취소·환급됩니다.
- 이미 취소됐거나 배송이 시작된 주문, 구독 첫 회 주문은 409입니다. 구독 주문은 상세 화면에
  "구독 주문은 구독 해지로 관리해요"를 보여 주고 [주문 취소]를 숨깁니다.
- 장바구니는 되살리지 않습니다.
- 기존 테스트 `order_history_test.dart`, `shop_checkout_test.dart`의 칩 글자 "모의 결제 완료"는 배송 단계 글자로 바꿨습니다.

## 오류 문구 · 사진 업로드 · 화면 폭

- **입력 검사 오류**(`backend/src/validation-error.ts`): DTO에 한국어 문구를 단 검사는 그 문구, class-validator의
  영어 기본 문구는 "입력값을 확인해 주세요." 한 문장으로 바꿉니다 (`ValidationPipe`의 `exceptionFactory`).
  서비스 코드가 직접 던지는 한국어 오류는 그대로입니다. 응답은 `{ statusCode: 400, message: '한 문장', error }`.
- **사진 업로드**(게시물 `PUT /posts/:id/photo`, 프로필 `PUT /users/me/photo`): 한도 5MB (`backend/src/photo-upload.ts`의 `@PhotoUpload()`).
  넘으면 413 "사진이 너무 커요. 5MB 이하로 올려 주세요." 앱은 사진을 긴 변 1280px, 화질 85로 줄여 올립니다(보통 1MB 아래).
  AI 사진 분석(`POST /ai/food`)은 이 범위가 아니라 10MB 한도와 multer 기본 문구 그대로입니다.
- **화면 폭:** 본문과 하단 탭바 모두 최대 폭 402로 가운데 정렬합니다(넓은 크롬 창). 쇼핑 카테고리 메뉴는 화면 폭에 맞춥니다.
  `frontend/test/screen_width_test.dart`가 폭 320·360·412에서 주요 화면(하단 탭 5개, 쇼핑 탭, 장바구니, 결제 확인,
  상품 상세, 주문 상세)이 넘치지 않는지 앱 글꼴(Noto Sans KR)로 확인합니다. 로그인 후 실제 데이터 화면과 팝업·시트는
  이 테스트 밖이라 크롬 개발자 도구로 한 번 더 보는 것이 좋습니다.

## 앱 아이콘 · 웹 정보

- 웹 탭 제목과 앱 이름은 Antifreeze, 설명은 "AI로 식단을 기록하고 크루와 함께하는 다이어트 앱"입니다
  (`frontend/web/index.html`, `manifest.json`). 배경색 `#F3F8F7`(앱 배경), 테마색 `#12332A`(앱 주색).
- **아이콘 출처:** 팀 로고 `frontend/assets_src/antifreeze_logo.png`(1024×1024, 커밋하지 않음)로 만들었습니다.
  - `web/favicon.png`(32px), `web/icons/Icon-192.png`, `Icon-512.png`: 가장자리의 흰 배경만 투명하게 하고 캐릭터를 꽉 차게.
  - `web/icons/Icon-maskable-192.png`, `-512.png`: 배경 `#F3F8F7`을 채우고 캐릭터를 가운데 안전 영역(지름 80% 원) 안에 둠.
  - Pillow로 만들었고, 만든 스크립트는 저장소에 넣지 않았습니다. 로고가 바뀌면 같은 방식으로 다시 만들면 됩니다.
- 안드로이드 앱 이름도 Antifreeze입니다 (`AndroidManifest.xml`). iOS 이름은 그대로 둡니다.
- 프로필의 배송지 관리·결제 수단은 기기에만 저장하는 예시 기능이라, 화면에 "모의 결제에서는 쓰이지 않아요."를 적었습니다.

## 상품 이미지

상품 이미지는 외부 주소로 불러오지 않고 앱에 넣은 파일을 씁니다 (`frontend/lib/features/shop/presentation/product_image.dart`).

1. 상품의 `imageUrl`이 있으면 그 이미지 (불러오지 못하면 2번으로). 지금은 상품 사진 `photos/p01~p16.jpg`
   - 정사각형에 가까운 사진(가로/세로 0.8~1.25)은 칸을 꽉 채우고(cover), 가로나 세로로 긴 사진(p11~p13)은
     잘리지 않게 전부 보여 주며(contain) 남는 곳은 흰 배경으로 채웁니다. 모서리는 둥글게 자릅니다.
2. 상품 이름 키워드로 고른 일러스트 (앞 규칙이 먼저)
3. 종류(식재료·밀키트·간식)별 일러스트
4. 앱 색상에 맞춘 아이콘 카드

| 일러스트 | 이름 키워드 / 종류 |
|---|---|
| `lunchbox.svg` | 도시락 |
| `salad.svg` | 샐러드 |
| `drink.svg` | 음료, 주스, 쉐이크, 셰이크, 드링크, 라떼 |
| `chicken.svg` | 닭가슴살 |
| `yogurt.svg` | 요거트, 요구르트, 그릭 |
| `steak.svg` | 스테이크 |
| `stirfry.svg` | 볶음 |
| `stew.svg` | 전골, 어묵탕, 찌개, 짜글이, 국밥 |
| `type_ingredient.svg` / `type_mealkit.svg` / `type_snack.svg` | 종류: 식재료 / 밀키트 / 간식 |

**출처와 라이선스**

- **p01~p16 상품 사진** (`frontend/assets/images/products/photos/`): 각 판매처(SSG.COM, 쿠팡, 컬리) 대표 이미지,
  수업 발표·시연용, 상용 목적 아님. 번호는 `backend/data/products.csv`의 상품 순서와 같습니다.
  앱의 쇼핑 탭 아래에도 "상품 이미지 출처: 각 판매처 (수업 발표용)"라고 표시합니다.
  300KB가 넘던 p07은 가로 600px로 줄였고, 원본은 `frontend/assets_src/`에 두며 커밋하지 않습니다(`.gitignore`).
- **영양 정보** (`backend/data/products.csv`의 칼로리·탄수화물·단백질·지방·영양기준 칸): p16은 SSG 상품 페이지,
  p01~p03·p10~p15는 FatSecret에서 확인한 값입니다. 확인되지 않은 칸은 비워 두었고, 앱에는 "–"로 나옵니다.
  참고용이며, 상품 상세 화면에도 "영양 정보는 참고용이에요. 정확한 값은 판매처에서 확인해 주세요."라고 표시합니다.
- **p04~p09 밀키트**는 같은 종류 음식의 일반값(지니어트, FatSecret)으로 추정했습니다. 실제 상품 값이 아니라서
  영양기준에 "추정"을 붙였고(예: `1인분(300g) 추정`), 상세 화면에는 "비슷한 음식의 일반적인 값으로 추정했어요.
  정확한 값은 판매처에서 확인해 주세요."라고 표시합니다. 쇼핑 추천은 추정값을 근거로 고단백·저지방 같은 영양 특징을
  말하지 않고, 칼로리를 말할 때는 "추정"을 붙입니다.
- **SVG 일러스트 11개** (`frontend/assets/images/products/*.svg`): 이 프로젝트를 위해 직접 그렸습니다
  (앱 색상 `#12332A`, `#4FB6C9`, `#E9A23B` 등과 물방울 배경). 사진이 없거나 불러오지 못할 때 대신 나옵니다.
`salad.svg`, `lunchbox.svg`, `type_mealkit.svg`의 그림 부분은 팀 앱 에셋 `assets/images/shop_0.svg`, `shop_2.svg`, `shop_1.svg`의
도형을 키워서 옮긴 것입니다 (원본 파일은 그대로 둠). 일러스트는 이 프로젝트 안에서 자유롭게 쓸 수 있습니다.

## 어떤 파일을 어느 폴더에서 가져왔는지

재료 폴더는 모두 `E:\Dev\project\hap` 안에 있고, 읽기만 했습니다.

| 재료 이름 | 실제 위치 | 내용 |
|---|---|---|
| team_latest_1207 | `hap\copy\NV-Alchemy-main` | 팀 앱 `main` 브랜치 (git `origin/main` e9b12da, 12/4와 같은 코드) |
| team_latest_1207 | `hap\copy\NV-Alchemy-howjung-shop-backend` | 팀 백엔드 (`howjung-backend` 9cda6a8에 쇼핑 모듈과 팀 보강을 더한 것) |
| nv_alchemy | `hap\nv_alchemy` | 내 작업본 (쇼핑 앱 화면, 회원가입 [다음] 테스트) |

`hap\antifreeze`(11/26 초기 버전)와 `hap\NV-Alchemy`(git clone)는 비교만 하고 가져오지 않았습니다.

### backend: 팀 최신을 그대로 사용

`hap\copy\NV-Alchemy-howjung-shop-backend`를 통째로 복사했습니다 (`node_modules`, `dist`, `.env` 제외).
쇼핑 모듈(`shop`, `cart`, `orders`, `subscriptions`, `scripts/seed-products.ts`, `data/products.csv`)이 이미 들어 있습니다.
아래 버그도 모두 고쳐져 있어 백엔드 코드는 고치지 않았습니다.

| 버그 | 이 버전에서의 상태 |
|---|---|
| 회원가입 [다음] | 앱 쪽 버그였고, 팀 앱에서 고쳐짐 (`pushNamed<Object?>`) |
| 피드 `hasPhoto` | post entity에 `hasPhoto`가 있고, 피드 응답에 들어감 |
| 게시물 사진 API | `PUT`/`GET /posts/:id/photo` 있음 |
| 탈퇴할 때 데이터 삭제 | 크루, 게시물, 좋아요, 댓글, 알림, 문의, 장바구니, 주문, 구독, 체중, 식단을 모두 지움 |

새로 만든 파일은 `backend/.env.example` 하나입니다 (변수 이름만 적음).

### frontend: 팀 최신을 기준으로 쇼핑만 끼워 넣음

기준은 `hap\copy\NV-Alchemy-main\flutter_apps` 전체입니다 (`build`, `.dart_tool` 제외).
팀 기능(AI 코치 채팅, 크루, 크루 미리보기, 사용자 프로필, 비밀번호 찾기, 알림 설정, 프로필 사진, 1:1 문의 등)은 하나도 빼지 않았습니다.

**nv_alchemy에서 그대로 가져온 파일** (`hap\nv_alchemy\frontend\flutter_apps\` 아래)

| 파일 | 내용 |
|---|---|
| `lib/core/api/shop_api.dart` | 쇼핑·장바구니·주문·구독 API 호출 |
| `lib/features/shop/presentation/shop_tab.dart` | 쇼핑 탭 (AI 추천 상품, 상품 목록) |
| `lib/features/shop/presentation/shop_ui.dart` | 쇼핑 공용 위젯 |
| `lib/features/shop/presentation/checkout_screens.dart` | 장바구니, 모의 결제 |
| `lib/features/shop/presentation/subscribe_screen.dart` | 데모 구독 |
| `lib/features/shop/presentation/order_history_screen.dart` | 주문·구독 내역 |
| `lib/core/navigation/app_routes.dart` | 팀 파일과 쇼핑 부분만 달라서 nv_alchemy 버전을 씀 (`/shop/orders` 추가, 예전 가짜 쇼핑 경로 해제) |
| `test/shop_tab_test.dart` | 그대로 가져옴 |
| `test/shop_checkout_test.dart` | 그대로 가져옴 |
| `test/shop_subscribe_test.dart` | 그대로 가져옴 |
| `test/order_history_test.dart` | 그대로 가져옴 |
| `test/sign_up_next_test.dart` | 가져온 뒤 고침 (아래 참고) |

**팀 파일에 쇼핑 부분만 옮겨 넣은 파일**

| 파일 | 바꾼 내용 |
|---|---|
| `lib/features/home/presentation/home_screens.dart` | 쇼핑 탭을 `ShoppingTab`에서 `ShopTab(active:, todayMeals:)`로 바꿈. 가짜 쇼핑 탭에서만 쓰던 상태와 하단바 숨김을 정리. 팀의 `dayCalories` 등은 유지 |
| `lib/features/profile/presentation/profile_tab.dart` | "주문 · 구독 내역"이 `/shop/orders`를 열게 함. 탈퇴 화면은 서버(`GET /subscriptions`)에 진행 중인 구독이 있을 때만 해지 안내를 보여 주고, 해지하고 돌아오면 다시 확인. 안내 문구를 "모의 주문 · 구독 기록도 함께 삭제돼요."로 바꿈 (서버가 실제로 지우므로). 팀의 비밀번호 확인 탈퇴는 그대로 둠 |
| `lib/core/state/user_data.dart` | 기기에 저장하던 `hasSubscription` 제거 (서버에서 확인하도록 바뀜) |
| `lib/features/shopping/presentation/shopping_tab.dart` | `hasSubscription = ...` 한 줄만 제거 (2026-12-09 정리하며 파일째 지움) |
| `pubspec.yaml` | `url_launcher`(상품 페이지 열기) 추가. 테스트용으로 `url_launcher_platform_interface`, `plugin_platform_interface`를 dev 의존성에 추가 |
| `test/profile_tab_test.dart` | 구독 서버 응답을 흉내 내는 `MockClient`를 넣음. "모든 구독이 해지되면 안내 숨김" 테스트를 추가. 로그인 상태라 포인트 표시를 `···P`로 기대하도록 고침 |
| `test/user_data_test.dart` | `hasSubscription` 저장·복원 확인 부분 제거 |

**`sign_up_next_test.dart`를 고친 이유:** 팀이 12/4에 회원가입 화면에 휴대폰 번호 필수 칸을 추가했습니다.
예전 테스트는 이 칸을 채우지 않아서 [다음]을 눌러도 "휴대폰 번호를 확인해 주세요"에서 멈췄습니다 (10건 중 4건 실패).
앱 코드는 그대로 두고, 테스트가 휴대폰 칸에 `010-1234-5678`을 넣게 바꿨습니다. 휴대폰 번호 형식 검사 사례도 1건 추가했습니다.

**예전 가짜 쇼핑 화면:** 통합 때는 `features/shopping/presentation/shopping_tab.dart` 안의 `ShoppingTab`, `CartScreen`,
`CheckoutScreen`, `OrderCompleteScreen`, `OrdersScreen`을 지우지 않고 경로와 탭 연결만 끊었습니다.
2026-12-09 정리 작업에서 폴더째 지웠습니다(테스트·이미지·경로 포함, 목록은 CLAUDE.md "정리한 목록").

## 통합할 때 확인한 결과 (2026-12-07)

| 명령 | 결과 |
|---|---|
| `npm install` | 성공 |
| `npm run build` | 성공 |
| `npm test` | 19개 묶음, 108개 테스트 모두 통과 |
| `flutter pub get` | 성공 |
| `flutter analyze` | info 1건 (`test/home_sync_test.dart:1046`, 팀 원본에 원래 있던 문자열 보간 안내) |
| `flutter test` | 146개 모두 통과 |
| `RESEND_API_KEY`, `MAIL_FROM` 없이 서버 시작 | 시작 단계에서 오류 없음 (메일 변수는 비밀번호 찾기 요청 때만 읽음) |
