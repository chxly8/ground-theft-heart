# GTH: Grand Theft Heart

커플 심부름을 GTA 스타일 미션으로 바꿔주는 지도 웹앱.
여친이 지도에 퀘스트를 찍어 보내면, 남친이 수락하고 완료 보고를 하고, 여친이 확인하면 하트가 쌓여.

## 폴더 구성
```
index.html               앱 전체 (HTML·CSS·JS 한 파일)
manifest.webmanifest     홈 화면에 추가할 때 앱 이름·아이콘
icons/                   앱 아이콘 (192·512·애플 터치·마스커블)
.nojekyll                GitHub Pages 설정용 빈 파일 (지우지 마)
supabase/setup.sql       Supabase에 한 번 실행할 SQL
```

## 1. GitHub Pages에 올리기
1. GitHub에서 새 저장소 만들기 (예: `gth`)
2. 이 폴더 안의 파일을 **전부** 올리기 (`.nojekyll`, `icons` 폴더 포함)
3. 저장소 **Settings → Pages → Branch: main / (root) → Save**
4. 1~2분 뒤 `https://내아이디.github.io/gth/` 로 접속

이 상태로는 **데모 모드**야. 한 기기 안에만 저장되고, 로그인 화면의 베타 버튼으로 바로 테스트할 수 있어.

## 2. Supabase 연결 (두 폰에서 실시간으로)
1. supabase.com → 새 프로젝트 만들기
2. **SQL Editor → New query** → `supabase/setup.sql` 내용 전부 붙여넣고 **Run**
3. **Authentication → Sign In / Providers → Email** → **Confirm email 끄기**
   (아이디를 내부용 가짜 이메일로 바꿔 가입하는 방식이라, 이메일 인증을 끄지 않으면 가입이 안 돼)
4. **Project Settings → API**에서 `Project URL`과 `anon public` 키 복사
5. `index.html` 아래쪽 `CONFIG`에 붙여넣고 커밋
   ```js
   SUPABASE_URL: 'https://xxxx.supabase.co',
   SUPABASE_ANON_KEY: 'eyJ...',
   ```
   anon 키는 원래 공개용이라 GitHub에 올려도 괜찮아. 데이터는 SQL의 보안 규칙(RLS)이 지켜줘.

## 3. 베타테스트
- 로그인 화면 **여친으로 시작 / 남친으로 시작** → 베타 계정으로 바로 입장
  - 여친 `beta_gf`(유나) · 남친 `beta_bf`(민준) · 비밀번호 `beta1234`
  - 처음 누르면 두 계정이 자동으로 만들어지고 연결되고, 샘플 미션 3개가 들어가
- **가상 위치**: 위치 권한이 없거나 위치를 못 찾으면 자동으로 켜져. 파란 화살표를 끌거나 지도를 길게 눌러서 이동
- **가상지도**: 실제 지도를 못 불러오면 자동으로 코드로 그린 도시 지도로 바뀌어
- 오른쪽 위 이름 버튼 → **테스트 도구**: 가상 위치 켜기/끄기, 지도 종류 전환, 샘플 미션 보내기, 데모 데이터 초기화
- ⚠️ 베타 비밀번호는 코드에 공개돼 있어. 정식으로 쓸 때는 `CONFIG.BETA.enabled`를 `false`로 바꿔줘

## 4. 쓰는 법
- 여친: 회원가입 때 **여친** 선택 → 초대코드 받기
- 남친: 회원가입 때 **남친** 선택 → 초대코드 입력 → 연결
- 여친: **＋ 미션 보내기** → 지도를 움직여 블립 맞추기(검색 가능) → 아이콘·이름·한마디·하트 → 보내기
- 남친: 새 퀘스트 알림 → **수락하기** → 분홍 경로선 따라 이동 → **완료 보고**
- 여친: **확인하고 ♥ 주기** → 남친 화면에 "미션 성공" + 하트 적립
- 길찾기 버튼은 카카오맵으로 열려
- 폰에서 **공유 → 홈 화면에 추가**하면 앱처럼 전체 화면으로 열려

## 참고
- 지도: CARTO Voyager 타일 + OpenStreetMap 데이터
- 장소 검색: OpenStreetMap Nominatim (무료라 가게 이름 검색은 약할 수 있어)
- 위치 기능은 https 주소(GitHub Pages)에서만 작동해
- 효과음은 직접 만든 신스음이고, `CONFIG.SOUND: false`로 끌 수 있어
