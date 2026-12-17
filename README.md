# ACENT Project

GitHub의 이슈, 저장소, 프로젝트를 한 창에서 관리하는 macOS 앱입니다. 이슈·댓글·상태 같은 업무 데이터는 모두 GitHub에 저장하므로 앱을 지워도 업무는 그대로 남습니다.

## 설치

**요구 사항:** macOS 14 이상, Apple Silicon(M1 이후) Mac. Intel Mac은 지원하지 않습니다.

1. [최신 릴리스](https://github.com/acent-labs/acent-project/releases/latest)의 Assets에서 `ACENT-Project-<버전>-macOS.zip`을 내려받습니다.
2. 내려받은 ZIP을 열면 나오는 **ACENT Project.app**을 **응용 프로그램** 폴더로 옮깁니다.
3. 앱을 엽니다. 인터넷에서 내려받은 앱이라는 확인 창이 나오면 **열기**를 누릅니다. Apple 공증을 받은 앱이라 이 창은 처음 한 번만 나옵니다.
4. **GitHub로 로그인**을 누르면 코드가 나옵니다. **GitHub에서 코드 입력**을 누르면 코드가 복사되고 [GitHub 기기 인증 화면](https://github.com/login/device)이 열립니다. 코드를 붙여 넣고, 승인 화면의 앱 이름이 **ACENT Project**, 소유자가 `acent-labs`인지 확인한 뒤 승인합니다.
5. 승인하면 내 개인 저장소와 소속 조직의 저장소·프로젝트 가운데 나에게 권한이 있는 것을 모두 불러옵니다. 따로 설치할 것은 없습니다. 조직이 [OAuth 앱 접근 제한](https://docs.github.com/en/organizations/managing-oauth-access-to-your-organizations-data/about-oauth-app-access-restrictions)을 켜 두었다면 승인 화면에서 그 조직에 접근을 요청하고, 조직 관리자가 승인한 뒤에 그 조직의 비공개 저장소가 보입니다.

웹 로그인 대신 이 Mac의 GitHub CLI(`gh auth login`) 계정이나 개인 액세스 토큰(PAT)으로 연결하려면 로그인 화면의 **다른 로그인 방법**을 여세요. 자세한 내용은 [인증](#인증)에 있습니다.

### 업데이트

앱은 실행 중 6시간마다 새 버전을 확인합니다. 앱 메뉴의 **업데이트 확인…**으로 바로 확인할 수도 있습니다. 새 버전이 있으면 설치할지 묻고, 설치를 고르면 서명을 확인한 뒤 앱을 바꾸고 다시 엽니다. 자동으로 내려받거나 묻지 않고 설치하지 않습니다.

## 기능

아래 예시 화면의 GitHub 프로젝트명과 저장소명은 원본 데이터입니다.

### 글꼴과 글자 크기

상단 톱니바퀴 또는 **⌘,** 로 설정을 열고 **글꼴**과 **글자 크기**를 선택하세요. 시스템 기본 글꼴과 이 Mac에 설치된 한글 지원 글꼴을 사용할 수 있습니다. 본문은 16pt가 기본이며 14·16·18·20pt 중에서 고를 수 있습니다. 변경은 미리보기와 열린 창에 바로 반영되고 이 Mac에 저장됩니다. 코드와 명령어는 고정폭으로 표시합니다.

### 프로젝트 홈

첫 화면에서 열린 GitHub Projects의 진행률을 비교합니다. 핀을 누르면 자주 보는 프로젝트가 위로 올라갑니다. 프로젝트 이름은 보드를 열고, 숫자는 그 수치에 해당하는 카드 목록을 엽니다.

![프로젝트 홈 예시](docs/project-home.png)

- 상단에서 막힘·기한 초과·7일 내 마감·P0/P1·리뷰 대기를 선택하면 모든 프로젝트에서 해당하는 카드를 모아 봅니다. 한 이슈가 두 프로젝트에 있으면 서로 다른 카드 두 건으로 셉니다. 한 카드가 여러 조건을 충족할 수도 있습니다.
- **통합 업무**에서 프로젝트, 저장소, 담당자, 우선순위, 검색어를 조합하세요. **보기 저장**으로 사이드바에 추가하고 우클릭으로 지울 수 있습니다.
- **확인 기준 설정**을 누르면 각 프로젝트를 마지막으로 불러온 시점이 기록됩니다. **확인 후 변경**은 이후 갱신된 현재 카드를 보여줍니다. **여기까지 확인**으로 기준을 갱신합니다. 고정, 저장된 보기와 확인 시점은 이 Mac에서 계정별로 보관합니다.
- 기한은 프로젝트의 종료 날짜 또는 반복 주기 기준입니다. 날짜가 없거나 시작일만 있는 카드는 기한 초과에 포함하지 않습니다. **막힘**은 열린 선행 이슈, Blocked 상태·라벨 등을 반영합니다. **리뷰 대기**는 검토 단계 카드 또는 리뷰가 필요한 프로젝트 PR을 셉니다.
- 접근할 수 없는 카드는 제외합니다. 일부만 읽은 프로젝트는 경고를 표시하고 합계에서 제외합니다. 이슈가 프로젝트에 속해 있지 않으면 **이슈** 화면에서 찾을 수 있습니다.

<details>
<summary>통합 업무와 카드 편집 예시</summary>

![우선순위별 통합 업무](docs/project-work.png)

<img src="docs/project-fields.png" width="440" alt="상태, 우선순위, 날짜 편집">

</details>

### PR 검토와 병합

현황과 저장소에서 PR을 누르거나 프로젝트 카드에서 **PR 상세**를 선택합니다. 대화 탭에서 본문과 일반 댓글을 확인하고 댓글을 등록합니다. **변경 파일**에서 파일을 펼치면 GitHub가 제공하는 변경 내용을 볼 수 있습니다. 바이너리나 큰 변경에서 패치가 빠지면 원본을 확인하세요.

![PR 상세와 리뷰 예시](docs/pull-review.png)

- **리뷰 승인**과 **병합**은 확인 창에 표시된 커밋과 브랜치를 전송 전에 다시 조회합니다. 검토 중 커밋이 바뀌면 중단합니다. 본인이 작성한 PR은 직접 승인할 수 없습니다.
- 병합은 저장소에서 허용한 방식 중 하나를 사용합니다. 충돌·필수 리뷰·브랜치 보호 조건·CI 상태를 확인하고 GitHub가 병합 가능하다고 판단한 경우에만 요청합니다.
- 저장 결과가 불확실하면 원본을 확인하고 새로고침하세요. 실패한 댓글 초안은 PR 창을 닫기 전까지 보존합니다.

### 실패한 Actions 작업 재실행

저장소의 **CI** 탭 또는 최근 CI 실행에서 **실패 작업 재실행**을 선택합니다. 확인 창의 저장소, 브랜치, 실행 번호와 커밋을 확인하세요. 실패한 작업과 여기에 의존하는 작업이 다시 실행되며 러너 사용 비용이 발생할 수 있습니다.

![실패 작업 재실행 예시](docs/retry-actions.png)

요청 접수와 실행 결과는 별도로 표시합니다. 새 시도 번호와 상태를 자동으로 확인하며 오래 걸리는 실행은 행 오른쪽의 새로고침으로 다시 조회할 수 있습니다. 요청 결과가 불확실할 때는 같은 시도를 자동으로 재전송하지 않습니다.

### 현황과 저장소

- **현황·팔로업**: 리뷰 요청 PR, 내 PR 조치 필요(CI 실패·변경 요청·충돌), 기한 지남, CI 실패 저장소, 7일 안 마감, 담당자 없음·14일 이상 멈춤, 즐겨찾는 저장소
- **저장소**: 개인 + 소속 조직 저장소 전체, 검색·소유자·공개 범위·정렬 필터, PR·이슈·GitHub Actions 실행 기록, 연결된 프로젝트
- **프로젝트 (Projects v2)**: 보드 · 표 · 간트 · 인사이트, 저장소·담당자 필터, 항목 상세 시트
- **인사이트 추이**: GitHub API 가 과거 추이를 주지 않으므로 앱이 매일 `~/Library/Application Support/GitDesk/snapshots.json` 에 기록을 쌓아 그립니다.
- **저장소 이름 변경**: 저장소 이름이 바뀌거나 원래 이름으로 돌아가도 GitHub에서 같은 저장소임을 확인하면 즐겨찾기와 저장 보기의 저장소 필터를 현재 이름으로 표시합니다. 저장된 원본 이름과 사용자가 입력한 검색어는 자동으로 덮어쓰지 않습니다.

### 이슈 관리

사이드바에서 **이슈**를 선택하면 여러 저장소의 이슈가 함께 표시됩니다. 현황이나 저장소에서 이슈를 눌러도 같은 상세 패널이 열립니다. 이전 화면 버튼으로 돌아갈 수 있습니다.

![이슈 목록과 오른쪽 상세 패널 예시](docs/issues.png)

- 저장소와 열림·닫힘을 바꾸면 GitHub에서 다시 조회합니다. 제목·저장소·번호 검색, 담당자·라벨·마일스톤 필터, 정렬, 그룹화는 불러온 이슈에 적용합니다. 다음 페이지가 남아 있으면 목록 아래에서 추가로 불러오세요.
- **새 이슈**에서 저장소를 골라 제목과 본문을 입력합니다. 목록의 더 보기 또는 오른쪽 패널에서 담당자·라벨·마일스톤을 바꿀 수 있습니다. 이슈를 닫으면 열린 목록에서 빠지며 같은 패널에서 다시 열 수 있습니다.
- 댓글을 등록하고 내 댓글을 수정할 수 있습니다. 이슈와 댓글은 GitHub에 저장합니다. 계정별 조회 캐시와 작성 중인 초안은 메모리에만 보관합니다. 연결을 바꾸거나 앱을 종료하면 초안은 사라집니다.
- 저장 결과가 불확실하면 자동으로 재전송하지 않습니다. 먼저 GitHub 원본을 확인하세요. 편집 가능한 항목은 토큰과 저장소 권한에 따라 달라집니다.

### 하위 이슈와 의존성

이슈를 선택하고 **계층·의존성**을 엽니다. 상위 이슈나 관련 행을 누르면 해당 이슈로 이동합니다. 왼쪽 화살표로 이전 이슈에 돌아갈 수 있습니다. 하위 이슈 옆의 화살표는 다음 계층을 펼칩니다.

![계층·의존성 예시 데이터](docs/issue-relations.png)

- **하위 이슈**의 완료 수와 비율은 GitHub가 제공하는 직계 하위 이슈 요약입니다. 새 이슈를 만들 때 상위 ID를 함께 보내거나, 이미 있는 이슈를 연결합니다. 더 보기 메뉴에서 순서를 바꾸거나 연결을 해제할 수 있습니다. 다른 상위 이슈가 있으면 그 관계를 명시적으로 해제한 뒤 연결합니다.
- **선행 이슈**는 지금 선택한 이슈가 기다리는 작업입니다. **이 이슈가 막는 작업**은 반대로 현재 이슈를 기다리는 후속 작업입니다. 양쪽에서 기존 이슈를 연결하거나 해제할 수 있습니다. 연결 해제는 이슈 자체를 삭제하지 않습니다.
- 목록의 **막힘** 필터는 불러온 열린 이슈 중 GitHub에서 미완료 선행 이슈가 있다고 보고한 항목을 표시합니다. 프로젝트 홈에서는 보드 상태와 라벨도 함께 고려합니다.
- 번호(`#42`), `owner/repo#42`, GitHub 이슈 URL로 대상을 확인합니다. PR은 대상에서 제외됩니다. 변경 버튼은 실제 GitHub에 요청을 보냅니다. 응답을 잃으면 다시 조회하고 자동으로 쓰기를 반복하지 않습니다.
- [GitHub 하위 이슈](https://docs.github.com/en/issues/tracking-your-work-with-issues/using-issues/adding-sub-issues)는 상위 이슈당 100개, 중첩 8단계까지 지원합니다. [의존성](https://docs.github.com/en/issues/tracking-your-work-with-issues/using-issues/creating-issue-dependencies)과 계층을 변경하려면 Triage 이상 권한 및 토큰의 이슈 쓰기 권한이 필요합니다. 저장소·조직 정책이나 API 지원 여부에 따라 작업이 거부될 수 있습니다. 접근할 수 없는 관계는 표시되지 않을 수 있고, 일부만 조회된 영역에서는 관계를 편집할 수 없습니다.

### 프로젝트 필드 변경

프로젝트가 열려도 [카드 원본 저장소에 대한 접근 권한](https://docs.github.com/en/issues/planning-and-tracking-with-projects/managing-your-project/managing-access-to-your-projects)이 필요합니다. 일부 카드가 잠금으로 표시되면 토큰의 저장소 범위와 해당 유형의 읽기 권한(Issues 또는 Pull requests)을 확인하세요. 카드 내용과 PR 검사 결과·리뷰·이슈 의존성은 구분해서 표시합니다. 부분 조회 중에는 프로젝트 필드 편집과 해당 프로젝트의 확인 기준·스냅샷 갱신을 보류합니다. 조회하지 못한 카드는 보드 위치를 유지하고 홈의 카드 집계에서 제외합니다.

상태별 보드에서 카드를 다른 상태 열에 놓거나 항목 상세의 ‘상태’ 메뉴에서 새 값을 선택하면 GitHub에 바로 반영합니다. 우선순위 등 다른 필드로 묶은 보드에서는 드래그로 상태를 변경할 수 없습니다. 상태 필드가 명확하고 편집 권한이 있는 프로젝트에서만 변경할 수 있습니다.

상세에서 프로젝트에 있는 Priority 또는 우선순위 필드와 날짜를 수정할 수 있습니다. 저장 후 GitHub에서 다시 읽은 결과가 홈·보드·표·인사이트에 표시됩니다. 재조회까지 실패하면 직전 데이터를 유지합니다. 새로고침으로 상태를 확인한 뒤 다시 시도하세요.

<details>
<summary>예시 화면 · 보드와 상세에서 상태 변경</summary>

![완료 열로 옮긴 카드](docs/status-board.png)

<img src="docs/status-detail.png" alt="우선순위와 구분된 상태 메뉴" width="440">

</details>

## 인증

![ACENT Project 로그인 화면 예시](docs/github-login.png)

새 연결은 **GitHub로 로그인**을 먼저 표시합니다. ACENT Project에 나온 코드를 [GitHub 기기 인증 화면](https://github.com/login/device)에 입력하고 앱 이름과 계정을 확인한 뒤 승인하세요. 로그인 도중 취소하거나 실패하면 기존 연결을 유지합니다. **GitHub에서 코드 입력**을 누르면 이 Mac에 코드가 복사됩니다. 자동 복사에 실패하면 표시된 코드를 직접 복사하세요. 웹 로그인을 지원하지 않는 빌드에서는 **다른 로그인 방법**이 바로 펼쳐집니다.

**다른 로그인 방법**에서 이 Mac의 `gh auth login`으로 연결한 계정이나 개인 액세스 토큰(PAT)을 선택할 수 있습니다. 기존 인증 방식은 자동으로 변경하지 않습니다. 웹 로그인 인증 정보와 PAT는 서로 다른 키체인 항목에 보관합니다.

웹 로그인은 `acent-labs`가 등록한 OAuth 앱 **ACENT Project**를 씁니다. 승인 화면의 앱 이름과 소유자 `acent-labs`를 확인하세요. 로그인할 때 `repo`(비공개 저장소 읽기·쓰기), `read:org`(소속 조직 확인), `project`(Projects 읽기·쓰기) 권한을 요청합니다. gh CLI로 로그인할 때와 같은 범위이며, 앱은 나에게 권한이 있는 저장소·조직·프로젝트를 읽고 내가 앱에서 고른 작업만 GitHub에 씁니다. 연결을 끊으려면 GitHub 설정의 [Authorized OAuth Apps](https://github.com/settings/applications)에서 승인을 철회하세요.

0.5.10까지의 웹 로그인은 설치된 곳만 읽는 GitHub App을 썼습니다. 업데이트한 뒤에는 **GitHub로 로그인**을 한 번 다시 하세요. 이전 승인은 GitHub 설정의 [Authorized GitHub Apps](https://github.com/settings/apps/authorizations)에서 철회할 수 있습니다.

앱 번들은 `Resources/Info.plist`의 `GitDeskGitHubClientID`에 지정된 공개 Client ID로 [Device Flow](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps#device-flow)를 시작합니다. Client secret을 넣지 마세요. OAuth 앱 토큰은 만료되지 않아 따로 갱신하지 않습니다. `swift run`처럼 번들 설정이 없는 환경에서는 다른 로그인 방법을 사용하세요.

GitHub CLI와 classic 토큰으로 Projects를 조회하려면 `read:project`, 상태를 변경하려면 `project` 스코프와 해당 프로젝트의 편집 권한이 필요합니다. 권한을 바꾼 뒤 설정에서 다시 연결하세요.

조직용 fine-grained PAT를 쓸 때는 리소스 소유자와 조직 승인 상태를 확인하세요. ACENT Project는 조직 목록과 접근 가능한 저장소의 소유자 정보를 함께 사용합니다. 조직 목록에 빠진 소유자는 [조직 이름으로 Projects를 직접 조회](https://docs.github.com/en/issues/planning-and-tracking-with-projects/automating-your-project/using-the-api-to-manage-projects)합니다. 저장소 상세 정보를 불러올 수 없을 때는 [저장소 메타데이터](https://docs.github.com/en/rest/repos/repos#list-repositories-for-the-authenticated-user)로도 조직을 찾습니다. 두 경로 모두에서 조직이 보이지 않으면 자동으로 발견할 수 없습니다. 조직이 확인돼도 프로젝트와 카드의 조회·수정 범위는 GitHub 권한에 따릅니다.

### 키체인 암호 확인

ACENT Project는 시작할 때 키체인에서 인증 정보를 한 번 읽습니다. macOS는 로그인 키체인 항목을 읽는 앱을 두 가지로 확인하고, 통과하지 못한 확인마다 로그인 키체인 암호를 묻습니다.

1. **신뢰하는 앱.** 항목을 만든 앱의 서명 요구사항입니다. Developer ID로 서명된 앱이 만든 항목은 같은 팀(`88UAF8RKTZ`)이 서명한 같은 번들 ID의 다른 빌드도 통과합니다.
2. **파티션.** 서명 팀(`teamid:88UAF8RKTZ`) 또는 임시 서명 앱의 해시(`cdhash:…`)입니다. 앱이 항목을 고쳐 쓰면 그 앱의 값으로 바뀝니다.

정식 배포본은 Developer ID로 서명되므로 처음 로그인한 뒤에는 묻지 않습니다. 업데이트한 버전도 같은 팀 서명이라 두 확인을 통과합니다. 토큰 갱신(약 8시간마다)은 같은 항목을 고쳐 쓰지만 쓰기에서는 따로 묻지 않습니다.

임시 서명(`codesign -s -`) 앱은 빌드할 때마다 해시가 바뀌어 실행마다 두 번 묻습니다. 암호를 넣고 Enter를 누르면 **허용**(Allow, 이번만)이 선택되어 다음 실행에서 다시 묻습니다. 임시 서명 빌드가 토큰을 갱신하면 파티션이 그 빌드의 해시로 바뀌어, 그 뒤에는 Developer ID 서명본도 한 번 묻습니다. 이때 암호를 넣고 Enter 대신 **항상 허용**(Always Allow)을 누르면 다시 묻지 않습니다.

`scripts/make-app.sh`는 이 Mac에 ACENT Developer ID Application 인증서가 있으면 그 인증서로 로컬 빌드에 서명합니다. 타임스탬프와 공증이 없어 배포할 수 없습니다. 인증서가 없는 환경(CI 등)에서는 임시 서명을 사용합니다. 빌드 결과 줄 끝에 서명 주체가 표시됩니다. `ACENT_PROJECT_SIGN_IDENTITY=-`로 임시 서명을 강제하거나 다른 인증서 이름을 지정할 수 있습니다.

## 빌드

배포용 빌드는 GitHub Actions가 서명·공증·게시까지 합니다. 버전을 올린 PR을 병합하고 `v0.5.N` 태그를 푸시한 뒤 관리자가 배포를 승인하면 됩니다. 자세한 순서는 [배포 순서](docs/updates.md#배포-순서)에 있습니다.

일반 개발 빌드는 외부 업데이트 패키지 없이 실행됩니다. 자동 업데이트용 릴리스는 [별도 빌드와 검증 절차](docs/updates.md)를 따릅니다. 0.5.8 이하에는 업데이트 모듈이 없어서 최초 전환 시 한 번 직접 설치해야 합니다.

로컬에 [공식 Sparkle 2.11.0 전체 배포본](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.0)이 있으면 `bash scripts/test-sparkle.sh /path/to/Sparkle-2.11.0.tar.xz`로 격리 번들을 검사할 수 있습니다. 이 번들은 앱 로그인과 업데이트 요청을 시작하지 않고 자체 검사 후 종료됩니다.

패키지 버전은 사이드바 하단과 설정에서 확인합니다. 버전은 `Resources/Info.plist` 한 곳에서만 정합니다. `CFBundleShortVersionString`은 `0.5.N`, `CFBundleVersion`은 N이고, 로컬 빌드와 CI 빌드는 이 값을 그대로 씁니다. 정식 배포의 `v0.5.N` 태그도 이 값과 같아야 게시 워크플로를 통과합니다. 설치된 앱의 자동 업데이트는 `0.5.N`과 N이 맞는 업데이트만 받으므로 두 번호를 따로 올리지 않습니다. 새 버전을 배포할 때는 태그를 만들기 전에 `Resources/Info.plist`의 두 값을 함께 올립니다. 같은 번호의 빌드는 설정의 **빌드 커밋**(앱 정보의 `GitDeskSourceCommit`)으로 구분합니다.

```sh
./scripts/make-app.sh            # build/ACENT Project.app 생성
./scripts/make-app.sh --install  # 기존 앱이 없는 경우에만 /Applications에 설치
```

Xcode 로 열려면 `open Package.swift`. 개발 중에는 `swift run ACENTProject`를 사용합니다. 패키지와 실행 파일은 `ACENTProject`, 테스트 타깃은 `ACENTProjectTests`입니다.

번들 ID `app.git-desk.mac`, 키체인 항목, `~/Library/Application Support/GitDesk` 같은 일부 내부 값은 이전 이름(Git Desk)을 그대로 씁니다. 바꾸면 설치된 앱의 로그인·설정·기록·업데이트가 끊기기 때문입니다. 목록은 [제품명 전환과 호환성](docs/updates.md#제품명-전환과-호환성)에 있습니다.

## 코드 구조

- `Sources/ACENTProject/Core`: 인증(`Auth`), GitHub 클라이언트, 쿼리, 모델, 상태(`AppStore`), 프로젝트 기한 계산
- `Sources/ACENTProject/Views`: 화면 (현황, 저장소, 프로젝트 보드·표·간트·인사이트, 설정)
- `Sources/ACENTProject/Views/Theme.swift`: ACENT 디자인 시스템 색. 다크·라이트는 시스템 설정을 따르고, 포인트 색 Acent Blue는 follow up 대상에만 씁니다.
- `Resources/Brand`: 앱 아이콘과 워드마크 원본. `Resources/AppIcon.iconset`과 워드마크 경로는 [생성 스크립트](Resources/Brand/README.md)로 만듭니다.

## 라이선스

[MIT](LICENSE). 앱에 함께 들어 있는 Pretendard 글꼴은 [SIL Open Font License 1.1](Sources/ACENTProject/Resources/Fonts/Pretendard-OFL.txt)을 따릅니다.
