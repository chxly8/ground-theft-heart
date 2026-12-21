# GTH: Grand Theft Heart

커플 심부름을 GTA 스타일 미션으로 바꿔주는 지도 웹앱.
여친이 지도에 퀘스트를 찍어 보내면, 남친이 수락하고 완료 보고를 하고, 여친이 확인하면 하트가 쌓여.

## 폴더 구성
```
index.html               앱 전체 (HTML·CSS·JS 한 파일)
sw.js                    폰 알림을 받아서 띄워주는 파일 (지우지 마)
manifest.webmanifest     홈 화면에 추가할 때 앱 이름·아이콘
icons/                   앱 아이콘 (192·512·애플 터치·마스커블)
.nojekyll                GitHub Pages 설정용 빈 파일 (지우지 마)
supabase/setup.sql       Supabase SQL Editor에서 실행할 SQL
supabase/functions/send-push/index.ts   폰 알림 보내는 Edge Function
```

## 1. GitHub Pages에 올리기
1. GitHub에서 새 저장소 만들기 (예: `gth`)
2. 이 폴더 안의 파일을 **전부** 올리기 (`.nojekyll`, `icons` 폴더 포함)
3. 저장소 **Settings → Pages → Branch: main / (root) → Save**
4. 1~2분 뒤 `https://내아이디.github.io/gth/` 로 접속

Supabase 주소와 키는 이미 `index.html`에 들어가 있어. 바로 회원가입해서 쓰면 돼.

## 2. Supabase 연결 (두 폰에서 실시간으로)
1. supabase.com → 새 프로젝트 만들기
2. **SQL Editor → New query** → `supabase/setup.sql` 내용 전부 붙여넣고 **Run**
3. **Authentication → Sign In / Providers → Email** → **Confirm email 끄기**
   (아이디를 내부용 가짜 이메일로 바꿔 가입하는 방식이라, 이메일 인증을 끄지 않으면 가입이 안 돼)
4. **Project Settings → API**에서 `Project URL`과 `anon public` 키 복사
5. `index.html` 아래쪽 `CONFIG`에 붙여넣고 커밋 (지금 파일에는 이미 넣어져 있어)
   ```js
   SUPABASE_URL: 'https://xxxx.supabase.co',
   SUPABASE_ANON_KEY: 'eyJ...',
   ```
   anon 키는 원래 공개용이라 GitHub에 올려도 괜찮아. 데이터는 SQL의 보안 규칙(RLS)이 지켜줘.

## 3. 테스트 관련
- 베타 계정 버튼(여친으로 시작 / 남친으로 시작)은 **꺼져 있어**. 실제로 회원가입·로그인해서 쓰면 돼.
  - 다시 테스트하고 싶으면 `index.html`의 `CONFIG.BETA.enabled`를 `true`로 바꾸면 돼. 비밀번호가 코드에 공개되니까 테스트가 끝나면 다시 `false`로.
- **실제 위치**: 처음 열 때 위치 허용을 눌러줘. 거절했으면 브라우저 설정에서 이 사이트의 위치를 허용하고 ◎ 버튼을 누르면 돼
  - iPhone: 설정 → 앱 → Safari → 위치 / 주소창 왼쪽 메뉴 → 웹사이트 설정 → 위치
  - Mac Safari: Safari → 설정 → 웹사이트 → 위치
- **가상 위치**: 위치를 못 받을 때만 잠깐 켜져. 이름 버튼 → 지도 설정에서 직접 켤 수도 있어
- **가상지도**: 실제 지도를 못 불러오면 자동으로 코드로 그린 도시 지도로 바뀌어

## 4. 폰 알림 켜기 (한 번만 설정)
앱 안의 **알림 탭(종 버튼)** 은 설정 없이 바로 돼. 앱을 닫아도 폰에 알림이 오게 하려면 아래를 한 번 해줘.

1. Supabase → **SQL Editor**에서 최신 `supabase/setup.sql`을 다시 **Run** (여러 번 해도 괜찮아)
2. Supabase 왼쪽 메뉴 **Edge Functions → Deploy a new function → Via Editor**
   - 함수 이름: `send-push` (정확히 이 이름)
   - 편집기 내용을 지우고 `supabase/functions/send-push/index.ts` 내용을 전부 붙여넣고 **Deploy**
3. **Edge Functions → Secrets**에서 두 개 추가 (값은 따로 받은 `GTH-폰알림-비밀키.txt`에 있어)
   - `VAPID_PUBLIC_KEY`
   - `VAPID_PRIVATE_JWK`
   - ⚠️ 비밀키 파일은 GitHub에 올리지 마
4. 폰에서 알림 켜기
   - **아이폰**: Safari로 사이트 열기 → 공유 버튼 → **홈 화면에 추가** → 홈 화면의 **GTH 아이콘**으로 열기 → 종 버튼 → **폰 알림 켜기** → 허용
     (아이폰은 홈 화면에 추가한 앱에서만 알림이 돼. iOS 16.4 이상)
   - **안드로이드/맥**: 사이트에서 종 버튼 → **폰 알림 켜기** → 허용
5. 둘 다 각자 폰에서 4번을 해야 서로 알림을 받아

알림이 가는 때: 새 미션(→남친) · 미션 수락(→여친) · 성공 요청(→여친) · 미션 성공(→남친) · 다시 해줘(→남친) · 상점 새 아이템(→남친) · 아이템 구매(→여친) · 전달 완료(→남친)

## 5. 쓰는 법
- 여친: 회원가입 때 **여친** 선택 → 초대코드 받기
- 남친: 회원가입 때 **남친** 선택 → 초대코드 입력 → 연결
- 여친: **＋ 미션 보내기** → 지도를 움직여 블립 맞추기(검색 가능) → 아이콘·이름·한마디·시간 제한(없음/24시간)·하트 → 보내기
- 남친: 새 퀘스트 알림 → **수락하기** → 분홍 경로선 따라 이동 → **성공 요청**
- 여친: **미션 성공** (성공 요청이 없어도 수락된 미션이면 누를 수 있어) 또는 **다시 해줘**
- 24시간 제한 미션은 시간이 지나면 수락·성공 요청이 안 돼 (여친은 지울 수 있어)
- **상점**: 여친이 아이템과 가격(하트)을 올리면, 남친이 모은 하트로 구매 → 여친이 **전달 완료** 누르기
- 길찾기 버튼은 카카오맵으로 열려
- 폰에서 **공유 → 홈 화면에 추가**하면 앱처럼 전체 화면으로 열려

## 참고
- 지도: OpenFreeMap의 실제 지도 데이터(OpenStreetMap 기반)를 GTA VI 지도 색으로 직접 칠함. 키 필요 없음
  - OpenFreeMap이 안 되면 OpenStreetMap 기본 지도 → 그것도 안 되면 가상지도로 자동 전환
- 장소 검색: OpenStreetMap Nominatim (무료라 가게 이름 검색은 약할 수 있어)
- 위치 기능은 https 주소(GitHub Pages)에서만 작동해
- 효과음은 직접 만든 신스음이고, `CONFIG.SOUND: false`로 끌 수 있어
