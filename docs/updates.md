# ACENT Project 자동 업데이트

## 전환 순서

기존 0.5.8까지는 앱에서 업데이트를 확인할 수 없다. 최초 업데이트 지원 빌드는 0.5.9 이상으로 따로 설치한다. 일반 개발 빌드와 기존 CI 산출물에는 업데이터가 포함되지 않는다. `scripts/make-app.sh --install`은 /Applications에 기존 이름 또는 새 이름의 앱이 있으면 중단한다. 개발용 임시 서명본으로 기존 앱을 교체하지 않는다.

업데이트 지원 빌드는 실행 중 6시간 간격으로 새 버전을 확인하고, 앱 메뉴의 **업데이트 확인…**으로도 조회할 수 있다. 자동 다운로드와 무인 설치를 끈다. 사용자가 업데이트를 선택하면 Sparkle이 서명 검증과 교체, 재실행을 담당한다. 업데이트 서버에는 GitHub 업무용 로그인 정보를 보내지 않는다.

## 제품명 전환과 호환성

Mac에서 보이는 이름과 번들 파일명은 **ACENT Project**와 `ACENT Project.app`이다. 실행 파일, Swift 패키지, 소스 폴더(`Sources/ACENTProject`, `Tests/ACENTProjectTests`) 이름은 `ACENTProject`이고, 릴리스 환경 변수와 컴파일 조건은 `ACENT_PROJECT_*`이다. 앱 아이콘과 `ACENT PROJECT` 워드마크는 [브랜드 원본](../Resources/Brand/README.md)에서 만든다.

아래 표의 값은 이전 이름(Git Desk)을 쓰지만 바꾸지 않는다. 바꾸면 설치된 앱의 로그인·설정·기록·업데이트가 끊긴다.

| 구분 | 유지하는 값과 이유 |
|---|---|
| 설치 및 인증 | 정식 번들 ID `app.git-desk.mac`, 개발자 팀, 사용자 설정 키, PAT의 서비스와 계정 및 웹 로그인의 키체인 서비스(`app.git-desk.mac.github-app`)를 유지한다. 키체인 항목의 새 표시명은 새 항목을 만들 때만 적용한다. 기존 항목의 이름과 접근 권한은 일괄 변경하지 않는다. |
| GitHub | [저장소 및 앱 홈페이지](https://github.com/acent-labs/acent-project), [ACENT Project #5](https://github.com/orgs/acent-labs/projects/5), 웹 로그인용 OAuth 앱 ACENT Project(소유자 `acent-labs`, #58)를 사용한다. `GitDeskGitHubClientID` 키 이름은 유지하고 값은 OAuth 앱의 Client ID다. |
| 기록 | `~/Library/Application Support/GitDesk/snapshots.json`과 계정별 설정을 그대로 사용한다. 이름 변경만으로 파일을 복사하거나 이전할 필요가 없다. 경로를 변경할 때는 기존 파일 백업·중복 확인·복구 시험을 먼저 한다. |
| 릴리스 자동화 | 서명된 앱의 `GitDeskSourceCommit`과 `GitDeskPreviousBuild` 메타데이터, Sparkle 서명 계정 `git-desk-updates`를 유지한다. 이전 이름으로 서명된 앱과 키체인의 Sparkle 개인키가 이 값을 쓴다. |
| 업데이트 | 기존 앱은 저장소, HTTPS 피드와 버전별 ZIP 주소를 정확히 비교한다. 기존 서명키를 유지한다. 자동 게시 입력은 대상 저장소에 해당하는 ZIP과 `appcast.xml` 두 파일로 제한한다. |

### 이름 전환과 원복

| 용도 | 이전 경로 | 현재 설정 경로 |
|---|---|---|
| 저장소 | `acent-labs/git-desk` | `acent-labs/acent-project` |
| GitHub App 공개 페이지 | `https://github.com/apps/acent-git-desk` | `https://github.com/apps/acent-project` |
| 피드 | `https://github.com/acent-labs/git-desk/releases/latest/download/appcast.xml` | `https://github.com/acent-labs/acent-project/releases/latest/download/appcast.xml` |
| 릴리스 자산 | `Git-Desk-<버전>-macOS.zip` | `ACENT-Project-<버전>-macOS.zip` |

로컬 `origin` 주소는 `https://github.com/acent-labs/acent-project.git`이다. Git 작업 트리 연결을 점검하고 이전 경로를 쓰는 세션이 없어질 때까지 호환 링크를 유지한다.

앱은 저장소 목록에서 기존 GitHub 노드 ID와 위 두 이름 중 하나가 일치할 때만 즐겨찾기, 저장 보기의 저장소 필터와 현재 선택을 연결한다. 이름이 모두 보이거나 ID가 다르면 변환하지 않는다. 원래 설정은 저장된 형태로 남고, 사용자가 즐겨찾기를 해제하면 같은 저장소의 두 별칭을 함께 해제한다. 검색어, 프로젝트 ID, 작성 중인 초안과 쓰기 요청 주소는 변환하지 않는다. 원격 전환 직후에는 새로고침하고 대상 저장소를 다시 확인한다.

1. 기존 사용자에게 자동 업데이트를 이어 주려면 **기존 주소**로 전환 빌드를 먼저 제공하고 설치를 확인한다. `configure`가 전환용 번들에 `ACENTProjectRepositoryTransition`을 넣는다. 이 빌드에 한해 기존 서명 정책과 버전 증가 조건 아래 두 주소 쌍을 인식한다. 각 게시물의 피드와 자산 이름을 서로 섞을 수 없다. 이전 주소에서는 수동 전달용으로 동일한 바이트의 `manual/ACENT-Project-<버전>-macOS.zip`도 생성한다.
2. 웹 로그인은 OAuth 앱 ACENT Project를 쓴다(#58). `Resources/Info.plist`의 `ACENTProjectGitHubAppName`은 승인 화면에 나오는 등록 이름 `ACENT Project`와 같아야 한다. Client ID와 Device Flow 사용 설정을 대조한다. 기존 키체인 항목은 삭제하지 않는다.
3. 저장소 ID `1495895085`와 원격, 프로젝트 링크, 외부 워크플로 참조를 대조한다. 계획을 확인할 때는 `bash scripts/prepare-update.sh plan acent-labs/acent-project v0.5.11 10`처럼 대상과 실제 버전을 명시한다. 게시 워크플로는 저장소 ID와 허용된 전체 이름을 함께 확인한다. 기존 경로의 재사용은 피한다.
4. 이전 피드 주소에서 새 피드와 자산까지 실제로 내려받고 서명이 확인되는지 검증한다. 전환 빌드는 각 번들에 지정된 피드 한 곳만 요청한다. 이전 URL이 작동하지 않거나 전환 빌드를 건너뛴 0.5.9·0.5.10 사용자는 검증된 새 설치본을 직접 전달하는 경로가 필요하다. 새 피드가 기존 앱에 자동으로 적용된다고 가정하지 않는다.
5. 실패하면 게시를 중단하고 이전 이름의 사용 가능 여부부터 확인한다. 동일 등록과 저장소의 이름, 원격, 안내 이름, 링크를 원복한다. 이전 주소를 재확보할 수 없으면 기존 앱을 보존하고 별도 설치 경로를 안내한다. 이미 전달된 업데이트보다 높은 빌드 번호로 복구본을 다시 검증한다.

이전 서명본과 공증 자료는 당시의 태그와 검증 도구로 확인한다. 이름이 바뀐 번들은 별도 빌드로 서명과 공증을 새로 받아야 한다. 배포 전에 격리된 Mac에서 기존 설치본을 업데이트하여 실제 설치 파일명, 재실행, 키체인 재인증 여부와 기존 환경설정·기록을 확인한다. 같은 번들 ID를 쓰는 두 버전을 동시에 실행하지 않는다.

## 기본 오프라인 확인

저장소 루트에서 아래 검사를 실행할 수 있다. 외부 패키지와 실제 키가 필요 없다. 아래 `Git Desk.app` 예시는 이전 이름으로 서명된 0.5.8 자료다. 마지막 인수로 기존 Developer ID 서명 앱을 지정하면 임시 복사본의 서명 검사와 리소스 변조 거부까지 확인한다.

```sh
swift test --disable-automatic-resolution
bash scripts/test-update.sh
bash scripts/test-update.sh 'build/developer-id-0.5.8/Git Desk.app'
bash scripts/prepare-update.sh plan acent-labs/acent-project v0.5.10 9
```

`plan`은 공개 피드와 버전별 다운로드 주소만 계산한다. 테스트 XML의 서명 자리는 형식 검사용 가짜 데이터다. 이 검사로 실제 Sparkle 서명이나 설치 성공을 판단할 수 없다.

## 실제 프레임워크를 사용한 격리 검사

[공식 Sparkle 2.11.0 릴리스](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.0)에서 제공한 `Sparkle-2.11.0.tar.xz`를 사용한다. `scripts/sparkle-bundle.sh`에서 다음 SHA-256을 대조한 후 압축을 푼다.

```text
34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e
```

```sh
bash scripts/test-sparkle.sh /path/to/Sparkle-2.11.0.tar.xz
```

테스트와 릴리스는 같은 프레임워크 연결·복사·중첩 서명 검증 절차를 사용한다. 테스트 스크립트는 임시 폴더에 별도 ID `app.git-desk.mac.sparkle-test`로 0.5.9 검사 전용 앱을 만들고 임시 서명한다. 이 버전 번호는 게시된 버전이 아니다. 검사 앱은 GitHub 연결 전에 번들 안의 실제 프레임워크 위치와 버전, 델리게이트 연결, 피드와 공개키가 없는 상태에서 업데이트 확인이 차단되는지를 검사하고 종료한다. 이후 복사본의 내부 리소스를 바꿔 서명 검증이 거부되는지 확인한다. 테스트 실행 파일은 운영 번들 식별자 검사를 통과할 수 없다.

## 서명된 업데이트를 설치 전에 검증하기

`scripts/test-signed-update.sh`는 이전 이름으로 이미 서명된 0.5.9와 0.5.10 QA 자료만 입력받는다. 이 경로에서만 격리 QA 번들의 과거 실행 파일 이름을 허용한다. 키체인에 접근하거나 앱을 실행·설치하지 않는다. 검사 앱의 식별자는 `app.git-desk.mac.sparkle-test`이며 정식 릴리스 검증기에 넣으면 거부된다.

```sh
bash scripts/test-signed-update.sh "/path/to/old/Git Desk.app" "/path/to/appcast.xml" "/path/to/Git-Desk-0.5.10-macOS.zip"
```

기존 앱의 Developer ID 서명을 먼저 검사한다. 기존 앱에 내장된 공개키로 Sparkle 2.11.0이 생성한 XML 서명을 검증한 후 버전·번들·다운로드 주소·파일 크기·ZIP 서명을 확인한다. 이후 임시 디렉터리에 압축을 풀어 새 번들의 내부 코드 서명과 공개키도 확인한다. 서명 누락, XML 뒤에 붙인 데이터, 같은 길이의 XML·ZIP 변조, 같은 빌드 재사용, 다른 기준 앱을 거부하는지 확인한다. 이 절차는 로컬 검증 도구를 사용한다. 실행 중인 제품에서의 검증과 설치는 Sparkle에 맡긴다.

## 공개 전 준비

- 피드와 ZIP은 위 표의 지정된 HTTPS 주소 쌍만 허용한다. 경로가 바뀌어도 피드와 ZIP의 서명 검사를 끄지 않는다. 저장소 공개 여부나 게시 상태를 이 문서에서 보증하지 않는다.
- 저장소를 공개하면 소스와 이력, 공개 범위에 포함되는 이슈·PR·워크플로 기록도 외부에서 볼 수 있다. 전환 전 민감 정보와 공개 가능 범위를 점검하고 별도로 승인받는다.
- Developer ID Application과 공증 프로필 및 Sparkle 개인키가 있는 서명용 Mac은 공개 저장소의 Actions 러너로 등록하지 않는다. 서명용 계정은 `git-desk-updates`다. [Sparkle 키 관리](https://sparkle-project.org/documentation/)에 따라 키의 보관과 복구는 별도 관리한다. 개인키를 저장소·로그·Actions에 넣지 않는다.
- 게시 자동화는 2026-12-16에 켰다(#52). 워크플로는 아래 설정이 모두 있을 때만 실행된다. 하나라도 지우면 태그를 푸시해도 작업이 건너뛰어진다. ACENT Project의 업무용 PAT는 사용하지 않는다.

| 설정 | 값 |
|---|---|
| 저장소 변수 | `ACENT_PROJECT_UPDATES_ENABLED=true`. 지우거나 `false`로 바꾸면 게시가 멈춘다. |
| 환경 `acent-project-release` | 필수 승인자 대표님, 관리자 우회 불가, `v0.5.*` 태그에서만 배포. 환경 변수 `ACENT_PROJECT_UPDATE_PUBLIC_KEY`는 설치된 앱에 들어 있는 Sparkle 공개키와 같은 값이다. |
| 태그 규칙 | `refs/tags/v0.5.*`는 저장소 관리자만 만들 수 있고, 누구도 옮기거나 지울 수 없다. 공개된 태그를 다시 쓰지 않는다. |
| main 규칙 | PR과 필수 검사 `macos`를 거쳐야 병합된다. |

## 공증 전 로컬 준비와 검토

인자 없는 기본 실행은 0.5.9 시험본만 만든다. 캐시한 공식 Sparkle 2.11.0 배포본을 사용하고 Swift 패키지를 원격에서 해석하지 않는다. SDK 기본 경로는 `build/isolated-sparkle-2.11.0/sdk/Sparkle-2.11.0.tar.xz`이며 `ACENT_PROJECT_SPARKLE_ARCHIVE`로 다른 로컬 사본을 지정할 수 있다. 배포본이 없거나 체크섬이 다르면 중단한다.

| 단계 | 실행 형식 | 결과와 외부 통신 |
|---|---|---|
| 계획 | `bash scripts/prepare-update.sh plan acent-labs/acent-project v0.5.10 9` | 버전과 주소 형식만 계산한다. |
| 로컬 | `bash scripts/prepare-update.sh` 또는 `bash scripts/prepare-update.sh local acent-labs/acent-project v0.5.9 8` | `app.git-desk.mac.sparkle-test`로 테스트·빌드하고 임시 서명한다. 타임스탬프를 명시적으로 끄며 외부 제출 없이 종료한다. |
| 정식 후보 | `bash scripts/prepare-update.sh candidate REPO TAG PREVIOUS_BUILD` | 사용자 확인 후 Developer ID 보안 타임스탬프 요청이 발생한다. ZIP을 만든 후 **공증 제출 없이** 종료한다. |
| 재검사 | `python3 -B scripts/notary_review.py check TAG ZIP_SHA256` | 검토본의 파일·서명·기준 커밋을 다시 대조한다. 전송이나 앱 실행은 없다. |

기존 일괄 실행 모드인 `approved-release`는 거부한다. `ACENT_PROJECT_RELEASE_APPROVED`를 지정해도 외부 요청을 승인할 수 없다. 일반 개발용 `make-app.sh`나 설치 옵션은 사용하지 않는다. `make-app.sh`는 키체인 확인을 줄이려고 이 Mac의 Developer ID 인증서로 서명할 수 있지만 타임스탬프와 공증이 없어 배포 후보가 아니다([키체인 암호 확인](../README.md#키체인-암호-확인)).

### 검토 자료

검토 경로는 `build/notary-review/TAG/ZIP_SHA256/`이다. 기존 경로는 덮어쓰지 않는다. 로컬 시험본은 `preview.zip`, 정식 후보는 `notarize.zip`이다. 새 검토본은 최상위에 `ACENT Project.app` 하나만 허용한다. 각 ZIP을 다시 풀어 앱과 Sparkle, 두 XPC, Autoupdate, Updater.app을 검증하고 나서 `review.json`과 콘솔에 경로·바이트 수·SHA-256·버전·이전 빌드·커밋·작업 트리 상태·번들 ID·서명 결과를 남긴다. 검토 파일은 승인 증표가 아니다. 임시 서명본과 QA 식별자는 제출 자격이 없다.

태그와 SHA-256은 검토자가 **실제로 검토한 사본의 값**을 사용한다. 절차가 달라지거나 ZIP을 다시 만들면 새로운 검토가 필요하다. 제출 전 본인이 직접 입력해야 하는 승인 문구를 에이전트에 맡기거나 자동 입력하지 않는다. 검토 기록이나 승인에 개인키, 프로필의 인증 내용, 토큰을 넣지 않는다.

### 외부 통신이 있는 세 단계

1. **타임스탬프 승인.** 로컬 `HEAD`와 일치하는 검토된 태그, 깨끗한 작업 트리, 승인된 공개키 파일 경로 `ACENT_PROJECT_UPDATE_PUBLIC_KEY_FILE` 및 공식 배포본을 준비한다. 정식 후보 명령은 사용자 터미널에서 `TIMESTAMP`와 태그·커밋을 확인한 후에만 ACENT Developer ID Application으로 서명한다. Apple의 시각 인증 서비스와 통신한다. 정식 앱은 `app.git-desk.mac`, 팀은 `88UAF8RKTZ`이며 모든 구성품에 Hardened Runtime과 보안 타임스탬프를 요구한다. 이 단계에서는 공증 프로필이 필요 없다.
2. **Apple 공증 제출 승인.** 승인된 공증 프로필의 이름만 `ACENT_PROJECT_NOTARY_PROFILE`로 제공한다. 기존 프로필 사용 승인과 새 인증 수단 설정 승인은 분리한다. 사용자가 별도 명령 `python3 -B scripts/notary_review.py submit TAG ZIP_SHA256`을 선택하고, 재검사 결과와 전송 대상을 대조한 후 터미널에 `SUBMIT`과 해당 태그·해시 전체를 직접 입력해야 한다. CI·파이프·불일치·취소는 거부한다. 제출 대상은 검토한 ZIP과 바이트가 같은 임시 사본이다. 서명된 앱과 포함된 리소스가 Apple로 전송된다. 승인 시에도 제출 결과만 기록하고 멈춘다.
3. **티켓 첨부·최종 패키징 승인.** 동일 해시·태그의 시도 기록과 유효한 제출 ID의 `Accepted` 결과가 있을 때만 `python3 -B scripts/notary_review.py finalize TAG ZIP_SHA256`으로 진행한다. `ACENT_PROJECT_SPARKLE_ARCHIVE`를 지정하고 `FINALIZE`와 태그·해시를 다시 확인한다. 검토한 ZIP은 보존하고 임시로 푼 앱에 티켓을 첨부한다. 이 단계에서 Apple 서비스 및 Sparkle 전용 서명 키를 사용한다. Gatekeeper, 서명 및 티켓을 검증한 새 ZIP과 서명된 appcast.xml을 `build/updates/TAG/`에 남기고 파일별 새 해시를 출력한다. 자동 게시하지 않는다.

제출 전에 `submit-attempt.json`을 한 번만 생성한다. 성공 시 `accepted.json`, 유효한 제출 ID가 있는 거절 시 `not-accepted.json`을 남긴다. 응답 유실·통신 오류·불완전한 JSON·중단 시 같은 해시를 자동 재시도하지 않는다. 시도 기록을 지우지 말고 별도 승인 후 Apple에서 제출 ID와 처리 결과를 대조한다. 이 도구는 불명확한 접수의 수동 복구를 자동화하지 않는다.

### 게시와 설치는 별도 승인

- 일반 커밋과 브랜치 푸시는 개발 CI만 수행한다. 검토된 main의 보호된 `v0.5.N` 태그를 사용한다. 태그를 만들기 전에 `Resources/Info.plist`의 `CFBundleShortVersionString`을 `0.5.N`, `CFBundleVersion`을 N으로 올린 커밋을 main에 병합한다. 정식 후보 명령과 게시 워크플로는 두 값이 태그와 다르면 멈춘다. 첫 공개 릴리스 0.5.10의 이전 빌드는 9였다. 이후 후보의 `PREVIOUS_BUILD`는 9와 공개된 정식 빌드 중 가장 큰 값이다(0.5.10 공개 뒤에는 10). 게시 워크플로도 같은 값을 계산해 대조한다. 서명된 앱에 기록된 소스 커밋과 이전 빌드가 태그 커밋 및 이 기준과 일치해야 게시할 수 있다. 기존 ZIP과 시험용 버전은 게시하지 않는다.
- 게시 순서는 다음과 같다. 최종 ZIP과 XML의 해시를 검토한 뒤 태그를 푸시하면 게시 워크플로가 시작되어 `acent-project-release` 환경 승인을 기다린다. 그동안 `gh release create TAG --verify-tag --draft`로 초안을 만들고 `build/updates/TAG/`의 두 파일만 올린다. 초안의 파일 해시가 최종 산출물과 같은지 확인한 뒤 대표님이 Actions에서 배포를 승인한다. 워크플로는 테스트, 초안 파일의 해시와 Sparkle 서명, 공증, Gatekeeper, 소스 커밋을 다시 검사하고 통과하면 최신 릴리스로 공개한다. 초안이 없거나 검사가 실패하면 공개하지 않는다. 승인은 게시 결과까지 포함하므로 에이전트가 대신 승인하지 않는다.
- 최초 업데이트 지원 앱의 설치·기존 앱 교체와 실제 버전 간 업데이트 검증은 별도 승인을 받는다.

### 오프라인 회귀 검사

`python3 -B scripts/test_notary_review.py`는 별도 임시 작업 폴더와 모의 서명·공증 응답으로 승인 및 제출 경계를 검증한다. 실제 Apple 도구나 자격증명을 호출하지 않는다. `bash scripts/test-update.sh`에도 이 검사가 포함된다.

오류가 발생하면 게시를 중지한다. 기존 릴리스를 덮어쓰지 않고 마지막 정상 소스에 더 높은 빌드 번호를 부여해 다시 서명·공증한다.
