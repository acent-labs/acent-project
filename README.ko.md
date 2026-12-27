[English](README.md) | **한국어**

# ACENT Project

GitHub의 이슈, 저장소, 프로젝트를 한 창에서 관리하는 macOS 앱입니다. 이슈·댓글·상태 같은 업무 데이터는 모두 GitHub에 저장하므로 앱을 지워도 업무는 그대로 남습니다.

![보드 화면: 상단 조직 선택과 카드 번호](docs/ko/board.png)

![⌘K 명령 팔레트에서 이슈 번호 검색](docs/ko/command-palette.png)

## 설치

**요구 사항:** macOS 14 이상, Apple Silicon(M1 이후) Mac. Intel Mac은 지원하지 않습니다.

1. [최신 릴리스](https://github.com/acent-labs/acent-project/releases/latest)의 Assets에서 `ACENT-Project-<버전>-macOS.zip`을 내려받습니다.
2. 내려받은 ZIP을 열면 나오는 **ACENT Project.app**을 **응용 프로그램** 폴더로 옮깁니다.
3. 앱을 엽니다. 인터넷에서 내려받은 앱이라는 확인 창이 나오면 **열기**를 누릅니다. Apple 공증을 받은 앱이라 이 창은 처음 한 번만 나옵니다.
4. **GitHub로 로그인**을 누르면 코드가 나옵니다. **GitHub에서 코드 입력**을 누르면 코드가 복사되고 [GitHub 기기 인증 화면](https://github.com/login/device)이 열립니다. 코드를 붙여 넣고, 승인 화면의 앱 이름이 **ACENT Project**, 소유자가 `acent-labs`인지 확인한 뒤 승인합니다.
5. 승인하면 내 개인 저장소와 소속 조직의 저장소·프로젝트 가운데 나에게 권한이 있는 것을 모두 불러옵니다. 따로 설치할 것은 없습니다. 조직이 [OAuth 앱 접근 제한](https://docs.github.com/en/organizations/managing-oauth-access-to-your-organizations-data/about-oauth-app-access-restrictions)을 켜 두었다면 승인 화면에서 그 조직에 접근을 요청하고, 조직 관리자가 승인한 뒤에 그 조직의 비공개 저장소가 보입니다.

웹 로그인 대신 이 Mac의 GitHub CLI(`gh auth login`) 계정이나 개인 액세스 토큰(PAT)으로 연결하려면 로그인 화면의 **다른 로그인 방법**을 여세요. 자세한 내용은 [인증](#인증)에 있습니다.

### 업데이트

앱은 실행 중 6시간마다 새 버전을 확인합니다. 앱 메뉴의 **업데이트 확인…**으로 바로 확인할 수도 있습니다. 새 버전이 있으면 사이드바 아래에 **업데이트 \<버전\>** 표시가 나타나고, 그 표시를 누르면 바로 설치할 수 있습니다. 설치를 고르면 서명을 확인한 뒤 앱을 바꾸고 다시 엽니다. 업데이트가 없거나 확인에 실패하면 표시를 숨깁니다. 자동으로 내려받거나 묻지 않고 설치하지 않습니다.

## iOS (TestFlight)

iOS 17 이상용 ACENT Project는 TestFlight로 배포합니다. 공개 초대 링크는 첫 TestFlight 빌드가 승인된 뒤에 여기에 추가합니다. 설정과 업로드 절차는 [iOS TestFlight](docs/ios-testflight.md)에 있습니다.

## 기능

아래 예시 화면은 공개 저장소 `acent-labs/acent-project`의 이슈 제목과 데모 계정 데이터를 사용합니다.

### 화면 구성

사이드바에서 **프로젝트 홈**, **현황·팔로업**(처리할 건수 표시), **이슈**, **저장소**, 저장한 보기, 개별 프로젝트로 이동합니다. 저장한 보기와 프로젝트는 끌어서 순서를 바꿀 수 있고, 순서는 이 Mac에만 저장됩니다. 로그인한 뒤에는 상단 헤더 왼쪽, 창 제목 옆에서 현재 조직을 확인하고, 그 이름을 눌러 **모든 조직**, 로그인 계정, 각 조직 가운데 하나를 고릅니다. 사이드바를 접어도 같은 자리에서 조직을 바꿀 수 있습니다. 사이드바 아래에는 연결된 계정과 인증 방식, 조직 수, 마지막 동기화 시각이 보입니다. 새 버전이 있으면 그 위에 업데이트 표시가 나타납니다.

- **⌘R** 새로고침, **⌘K** 명령 팔레트, **⌘1** 현황·팔로업, **⌘2** 저장소, **⌘,** 설정
- **⌘K**를 누르면 명령 팔레트가 열리고 검색창에 바로 입력할 수 있습니다. `134`, `#134`, `acent-project#134`처럼 이슈·PR 번호를 치면 불러온 항목을 실시간으로 걸러 보여 주고, 제목과 저장소 이름으로도 찾습니다. 같은 저장소의 같은 번호는 한 줄로 합칩니다. ↑↓로 고르고 Enter 또는 클릭으로 해당 이슈·PR을 엽니다. Esc 또는 팔레트 바깥을 누르면 닫힙니다.
- 로그인된 동안 10분마다 자동으로 새로고침합니다.
- 시트 바깥(부모 창 내용)을 누르면 시트가 닫힙니다. 항목 상세, 관계 연결, 빈 새 이슈·보기 저장 창은 바로 닫힙니다. 작성 중인 이슈·댓글·보기 이름, 저장·조회 중, 확인·경고 창은 바깥을 눌러도 닫히지 않습니다. 팝오버는 기존처럼 바깥을 누르면 닫힙니다. **Esc**와 닫기 버튼은 그대로입니다.

### 언어, 글꼴, 글자 크기

상단 톱니바퀴 또는 **⌘,** 로 설정을 열고 **언어**, **글꼴**, **글자 크기**를 선택하세요. 언어는 **시스템 기본**, **한국어**, **English** 중에서 고르며, 바꾸면 열린 창에 바로 반영됩니다. 기본 글꼴은 macOS 기본 한글 글꼴인 **Apple SD Gothic Neo (기본)**이고, 앱에 들어 있는 Pretendard나 이 Mac에 설치된 한글 지원 글꼴로 바꿀 수 있습니다. 본문은 16pt가 기본이며 14·16·18·20pt 중에서 고를 수 있습니다. 변경은 설정의 미리보기와 열린 창에 바로 반영되고 이 Mac에 저장됩니다. 코드와 명령어는 고정폭으로 표시합니다.

![설정: 언어, 글꼴, 글자 크기](docs/ko/settings.png)

### 프로젝트 홈

첫 화면에서 열린 GitHub Projects의 진행률을 비교합니다. 핀을 누르면 자주 보는 프로젝트가 위로 올라가고, **고정만**과 검색으로 표를 좁힐 수 있습니다. 프로젝트 이름은 보드를 열고, 완료율과 숫자는 그 수치에 해당하는 카드 목록을 엽니다.

![프로젝트 홈 예시](docs/ko/home.png)

- 상단에서 막힘·기한 초과·7일 내 마감·P0 · P1·리뷰 대기를 선택하면 모든 프로젝트에서 해당하는 카드를 모아 봅니다. 한 이슈가 두 프로젝트에 있으면 서로 다른 카드 두 건으로 셉니다. 한 카드가 여러 조건을 충족할 수도 있습니다.
- **통합 업무**의 **업무** 메뉴에서 미완료·진행 중·막힘·기한 초과·담당자 없음·7일간 변경 없음·완료·전체 같은 기준을 고르고, 프로젝트, 저장소, 담당자, 우선순위, 검색어, **고정만**을 조합하세요. **보기 저장**으로 사이드바에 추가하고 우클릭 **보기 삭제**로 지울 수 있습니다.
- **확인 기준 설정**을 누르면 각 프로젝트를 마지막으로 불러온 시점이 기록됩니다. **확인 후 변경**은 이후 갱신된 현재 카드를 보여줍니다. **여기까지 확인**으로 기준을 갱신합니다. 고정, 저장된 보기와 확인 시점은 이 Mac에서 계정별로 보관합니다.
- 기한은 프로젝트의 종료 날짜 또는 반복 주기 기준입니다. 날짜가 없거나 시작일만 있는 카드는 기한 초과에 포함하지 않습니다. **막힘**은 열린 선행 이슈, Blocked 상태·라벨 등을 반영합니다. **리뷰 대기**는 검토 단계 카드 또는 리뷰가 필요한 프로젝트 PR을 셉니다.
- 접근할 수 없는 카드는 제외합니다. 일부만 읽은 프로젝트는 경고를 표시하고 합계에서 제외합니다. 이슈가 프로젝트에 속해 있지 않으면 **이슈** 화면에서 찾을 수 있습니다.

### 보드와 프로젝트

프로젝트는 보드 · 표 · 간트 · 인사이트로 봅니다. 보드 카드 맨 위에는 상태 아이콘과 함께 `#번호` 배지와 저장소 짧은 이름이 표시됩니다. 저장소 필터(메모(초안)만 포함)·담당자 필터(담당자 없음 포함), 보드의 필드별 그룹, 간트의 기간 기준(시작·종료 필드) 선택, 항목 상세 시트를 지원합니다.

상태별 보드에서 카드를 다른 상태 열에 놓거나 항목 상세의 ‘상태’ 메뉴에서 새 값을 선택하면 GitHub에 바로 반영합니다. 우선순위 등 다른 필드로 묶은 보드에서는 드래그로 상태를 변경할 수 없습니다. 상태 필드가 명확하고 편집 권한이 있는 프로젝트에서만 변경할 수 있습니다.

프로젝트가 열려도 [카드 원본 저장소에 대한 접근 권한](https://docs.github.com/en/issues/planning-and-tracking-with-projects/managing-your-project/managing-access-to-your-projects)이 필요합니다. 일부 카드가 잠금으로 표시되면 토큰의 저장소 범위와 해당 유형의 읽기 권한(Issues 또는 Pull requests)을 확인하세요.

### 현황과 저장소

![현황·팔로업 예시](docs/ko/status.png)

- **현황·팔로업**: 위쪽 요약(내 리뷰를 기다리는 PR, 기본 브랜치 CI 실패, 기한 지난 프로젝트 항목, 7일 안에 마감, 내가 연 PR, 나에게 할당된 이슈)과 패널(리뷰 요청받은 PR, 내 PR 조치 필요(CI 실패·변경 요청·충돌), 기한 지남, 7일 안에 마감, 내가 연 PR, 나에게 할당된 이슈, CI 실패 저장소, 담당자 없음·14일 이상 멈춤, 즐겨찾는 저장소)
- **저장소**: 개인 + 소속 조직 저장소 전체, 검색·소유자·공개 범위·즐겨찾기만·보관됨 포함 필터, 정렬(최근 푸시순·이름순·이슈·PR 많은 순·스타순), 상세의 **PR·이슈**, **CI**(GitHub Actions 실행 기록), **프로젝트** 탭, 클론 URL 복사
- **인사이트 추이**: GitHub API 가 과거 추이를 주지 않으므로 앱이 매일 `~/Library/Application Support/GitDesk/snapshots.json` 에 기록을 쌓아 그립니다.
- **저장소 이름 변경**: 저장소 이름이 바뀌거나 원래 이름으로 돌아가도 GitHub에서 같은 저장소임을 확인하면 즐겨찾기와 저장 보기의 저장소 필터를 현재 이름으로 표시합니다.

### PR 검토와 병합

현황과 저장소에서 PR을 누르거나 프로젝트 카드에서 **PR 상세 열기**를 선택합니다. **대화** 탭에서 본문과 일반 댓글을 확인하고 댓글을 등록합니다. **변경 파일**에서 파일을 펼치면 GitHub가 제공하는 변경 내용을 볼 수 있습니다.

- **리뷰 승인**과 **병합**은 확인 창에 표시된 커밋과 브랜치를 전송 전에 다시 조회합니다. 검토 중 커밋이 바뀌면 중단합니다. 본인이 작성한 PR은 직접 승인할 수 없습니다.
- 병합은 저장소에서 허용한 방식 가운데 **병합 방식** 메뉴에서 고른 것을 사용합니다. 충돌·필수 리뷰·브랜치 보호 조건·CI 상태를 확인하고 GitHub가 병합 가능하다고 판단한 경우에만 요청합니다.

### 실패한 Actions 작업 재실행

저장소의 **CI** 탭 또는 최근 CI 실행에서 **실패 작업 재실행**을 선택합니다. 확인 창의 저장소, 브랜치, 실행 번호와 커밋을 확인하세요. 실패한 작업과 여기에 의존하는 작업이 다시 실행되며 러너 사용 비용이 발생할 수 있습니다.

### 이슈 관리

사이드바에서 **이슈**를 선택하면 여러 저장소의 이슈가 함께 표시됩니다. 현황이나 저장소에서 이슈를 눌러도 같은 상세 패널이 열립니다.

- 저장소와 열림·닫힘을 바꾸면 GitHub에서 다시 조회합니다. 제목·저장소·번호 검색, 담당자·라벨·마일스톤 필터, 정렬, 그룹을 사용할 수 있습니다.
- **새 이슈**에서 저장소를 골라 제목과 본문을 입력합니다. 상세 패널의 **편집**으로 제목과 본문을 고치고, 댓글을 등록하거나 내 댓글을 수정할 수 있습니다.
- 이슈·PR의 본문과 댓글은 GitHub처럼 제목, 목록, 표, 코드 블록, 인용, 체크리스트로 보여 줍니다.
- 이슈를 선택하고 **계층·의존성**을 열면 하위 이슈와 선행·후속 관계를 확인하고 연결할 수 있습니다.

## 인증

새 연결은 **GitHub로 로그인**을 먼저 표시합니다. ACENT Project에 나온 코드를 [GitHub 기기 인증 화면](https://github.com/login/device)에 입력하고 앱 이름과 계정을 확인한 뒤 승인하세요. 로그인 도중 취소하거나 실패하면 기존 연결을 유지합니다.

**다른 로그인 방법**에서 이 Mac의 `gh auth login`으로 연결한 계정이나 개인 액세스 토큰(PAT)을 선택할 수 있습니다. 웹 로그인 인증 정보와 PAT는 서로 다른 키체인 항목에 보관합니다.

웹 로그인은 `acent-labs`가 등록한 OAuth 앱 **ACENT Project**를 씁니다. 로그인할 때 `repo`(비공개 저장소 읽기·쓰기), `read:org`(소속 조직 확인), `project`(Projects 읽기·쓰기) 권한을 요청합니다. 연결을 끊으려면 GitHub 설정의 [Authorized OAuth Apps](https://github.com/settings/applications)에서 승인을 철회하세요.

앱 번들은 `Resources/Info.plist`의 `GitDeskGitHubClientID`에 지정된 공개 Client ID로 [Device Flow](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps#device-flow)를 시작합니다. Client secret을 넣지 마세요. `swift run`처럼 번들 설정이 없는 환경에서는 다른 로그인 방법을 사용하세요.

### 연결이 끊겼을 때

앱을 열 때 네트워크가 끊겨 있거나 GitHub가 일시 오류를 주면 로그인 화면으로 가지 않습니다. 위쪽에 **GitHub에 연결할 수 없습니다** 띠가 나오고 자동으로 다시 연결합니다. 로그인 화면으로 가는 경우는 GitHub가 토큰을 거부했을 때뿐입니다.

GitHub CLI와 classic 토큰으로 Projects를 조회하려면 `read:project`, 상태를 변경하려면 `project` 스코프와 해당 프로젝트의 편집 권한이 필요합니다. gh 기본 로그인에는 이 스코프가 없어서, 설정에 `gh auth refresh -s read:project` 명령과 **복사** 버튼이 나옵니다.

### 키체인 암호 확인

정식 배포본은 Developer ID로 서명되므로 처음 로그인한 뒤에는 키체인 암호를 묻지 않습니다. 임시 서명(`codesign -s -`) 앱은 빌드할 때마다 해시가 바뀌어 실행마다 물을 수 있습니다. `scripts/make-app.sh`는 이 Mac에 ACENT Developer ID Application 인증서가 있으면 그 인증서로 로컬 빌드에 서명합니다.

## 빌드

배포용 빌드는 GitHub Actions가 서명·공증·게시까지 합니다. 자세한 순서는 [배포 순서](docs/updates.md#배포-순서)에 있습니다.

일반 개발 빌드는 외부 업데이트 패키지 없이 실행됩니다. 자동 업데이트용 릴리스는 [별도 빌드와 검증 절차](docs/updates.md)를 따릅니다.

```sh
./scripts/make-app.sh            # build/ACENT Project.app 생성
./scripts/make-app.sh --install  # 기존 앱이 없는 경우에만 /Applications에 설치
```

Xcode 로 열려면 `open Package.swift`. 개발 중에는 `swift run ACENTProject`를 사용합니다. 패키지와 실행 파일은 `ACENTProject`, 공유 코어 라이브러리는 `ACENTProjectCore`, 테스트 타깃은 `ACENTProjectTests`입니다.

번들 ID `app.git-desk.mac`, 키체인 항목, `~/Library/Application Support/GitDesk` 같은 일부 내부 값은 이전 이름(Git Desk)을 그대로 씁니다. 바꾸면 설치된 앱의 로그인·설정·기록·업데이트가 끊기기 때문입니다. 목록은 [제품명 전환과 호환성](docs/updates.md#제품명-전환과-호환성)에 있습니다.

## 코드 구조

- `Sources/ACENTProject/App`: 앱 진입점과 메뉴·단축키(`ACENTProjectApp`), 자동 업데이트(`ACENTProjectUpdater`)
- `Sources/ACENTProject/Core` (`ACENTProjectCore`): 인증, GitHub 클라이언트·쿼리·모델, 상태(`AppStore`), 명령 팔레트 검색(`CommandPalette`), 언어(`AppLanguage`, `L10n`), 프로젝트 홈·기한 계산, 이슈·관계·PR 작업, Actions 재실행, 마크다운 해석, 업데이트 정책. macOS 14+와 iOS 17+에서 컴파일한다.
- `Sources/ACENTProject/Views`: 화면 (사이드바와 설정은 `ContentView`, 명령 팔레트, 프로젝트 홈, 현황, 이슈 목록·상세·관계, PR 상세, 저장소, 프로젝트 보드·표·간트·인사이트)
- `Sources/ACENTProject/Views/Theme.swift`, `DesignSystem.swift`: ACENT 디자인 시스템 색과 컴포넌트
- `Resources/Brand`: 앱 아이콘과 워드마크 원본

## FAQ

### Linear나 GitHub 웹 대신 이 앱을 쓰는 이유는 무엇인가요?

Linear는 유료이고 데이터가 별도 저장소에 쌓입니다. 구독을 멈추거나 떠나면 작업 이력이 그 안에 남습니다. GitHub에는 이미 Issues, PR, Projects가 있지만 GitHub Desktop은 할 수 있는 일이 제한적이고, 웹은 여러 저장소와 보드를 오갈 때 느립니다. ACENT Project는 GitHub에 있는 기능을 Linear처럼 빠르게 다루는 네이티브 Mac 앱입니다.

### 별도 서버나 데이터베이스가 있나요? 인증은 어떻게 되나요?

없습니다. 앱은 GitHub API와 직접 통신합니다. 동기화 서버나 별도 DB는 없습니다. 인증 정보는 macOS 키체인에 저장합니다. GitHub OAuth 로그인과 `gh` CLI 로그인을 지원합니다.

### 앱을 지우면 데이터는 어떻게 되나요?

이슈, 댓글, PR, 프로젝트 상태와 필드는 모두 GitHub에 그대로 남습니다. 앱을 지우면 이 Mac에 있던 보기 설정과 캐시만 사라집니다.

### 왜 Apple Silicon과 macOS 14 이상만 지원하나요? Intel, Windows, Linux 계획은 있나요?

SwiftUI 네이티브 앱이고, 현재 팀 환경에 맞춰 Apple Silicon / macOS 14 이상부터 지원합니다. Intel, Windows, Linux 요청은 [GitHub Issues](https://github.com/acent-labs/acent-project/issues)로 받습니다.

### 무료이고 오픈소스인가요?

네. MIT 라이선스 오픈소스입니다. Developer ID로 서명하고 Apple 공증을 받은 `.zip` 빌드를 [GitHub Releases](https://github.com/acent-labs/acent-project/releases)에 무료로 공개합니다.

## 라이선스

[MIT](LICENSE). 기본 UI 글꼴은 Apple SD Gothic Neo입니다. 앱에 함께 들어 있는 Pretendard는 선택 글꼴로 남겨 두며 [SIL Open Font License 1.1](Sources/ACENTProject/Resources/Fonts/Pretendard-OFL.txt)을 따릅니다.

ACENT, ACENT Project 이름과 로고(앱 아이콘·워드마크)는 ACENT Co., Ltd.의 상표입니다. MIT 라이선스는 이 상표를 쓸 권한을 주지 않습니다. 코드를 고쳐 배포할 때는 다른 이름과 아이콘을 쓰세요.
<!-- claude-cloud-launch-test -->
