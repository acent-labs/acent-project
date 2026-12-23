# ACENT Project 자동 업데이트

## 전환 순서

기존 0.5.8까지는 앱에서 업데이트를 확인할 수 없다. 최초 업데이트 지원 빌드는 0.5.9 이상으로 따로 설치한다. 일반 개발 빌드와 기존 CI 산출물에는 업데이터가 포함되지 않는다. `scripts/make-app.sh --install`은 /Applications에 기존 이름 또는 새 이름의 앱이 있으면 중단한다. 개발용 임시 서명본으로 기존 앱을 교체하지 않는다.

업데이트 지원 빌드는 실행 중 6시간 간격으로 새 버전을 확인하고, 앱 메뉴의 **업데이트 확인…**으로도 조회할 수 있다. 예약 확인에서 새 버전이 있으면 대화상자를 띄우지 않고 사이드바 아래에 **업데이트 \<버전\>** 표시를 켠다. 그 표시를 누르면 기존 Sparkle 설치 흐름이 바로 열린다. 업데이트가 없거나 확인에 실패하면 표시를 숨긴다. 자동 다운로드와 무인 설치를 끈다. 사용자가 업데이트를 선택하면 Sparkle이 서명 검증과 교체, 재실행을 담당한다. 업데이트 서버에는 GitHub 업무용 로그인 정보를 보내지 않는다.

## 제품명 전환과 호환성

Mac에서 보이는 이름과 번들 파일명은 **ACENT Project**와 `ACENT Project.app`이다. 실행 파일, Swift 패키지, 소스 폴더(`Sources/ACENTProject`, `Tests/ACENTProjectTests`) 이름은 `ACENTProject`이고, 릴리스 환경 변수와 컴파일 조건은 `ACENT_PROJECT_*`이다. 앱 아이콘과 `ACENT PROJECT` 워드마크는 [브랜드 원본](../Resources/Brand/README.md)에서 만든다.

아래 표의 값은 이전 이름(Git Desk)을 쓰지만 바꾸지 않는다. 바꾸면 설치된 앱의 로그인·설정·기록·업데이트가 끊긴다.

| 구분 | 유지하는 값과 이유 |
|---|---|
| 설치 및 인증 | 정식 번들 ID `app.git-desk.mac`, 개발자 팀, 사용자 설정 키, PAT의 서비스와 계정 및 웹 로그인의 키체인 서비스(`app.git-desk.mac.github-app`)를 유지한다. 키체인 항목의 새 표시명은 새 항목을 만들 때만 적용한다. 기존 항목의 이름과 접근 권한은 일괄 변경하지 않는다. |
| GitHub | [저장소 및 앱 홈페이지](https://github.com/acent-labs/acent-project), [ACENT Project #5](https://github.com/orgs/acent-labs/projects/5), 웹 로그인용 OAuth 앱 ACENT Project(소유자 `acent-labs`, #58)를 사용한다. `GitDeskGitHubClientID` 키 이름은 유지하고 값은 OAuth 앱의 Client ID다. |
| 기록 | `~/Library/Application Support/GitDesk/snapshots.json`과 계정별 설정을 그대로 사용한다. 이름 변경만으로 파일을 복사하거나 이전할 필요가 없다. 경로를 변경할 때는 기존 파일 백업·중복 확인·복구 시험을 먼저 한다. |
| 릴리스 자동화 | 서명된 앱의 `GitDeskSourceCommit`과 `GitDeskPreviousBuild` 메타데이터, Sparkle 서명 계정 `git-desk-updates`의 키를 유지한다. 설치된 앱은 이 키의 공개키로 업데이트를 검증하므로 키를 바꾸면 업데이트가 끊긴다. |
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
2. 웹 로그인은 OAuth 앱 ACENT Project를 쓴다(#58). `Resources/Info.plist`의 `ACENTProjectGitHubAppName`은 승인 화면에 나오는 등록 이름 `ACENT Project`와 같아야 한다. Client ID와 Device Flow 사용 설정을 대조한다. 기존 키체인 항목은 삭제하지 않는다. 새 등록은 기본으로 만료되는 액세스 토큰(8시간)과 refresh_token을 주므로, 앱은 둘 다 키체인에 저장하고 만료 1분 전 또는 401 응답 때 refresh_token으로 한 번 갱신한 뒤 같은 요청을 다시 보낸다(#67에서 논의된 로그인 끊김). 등록이 만료되지 않는 토큰을 주면 refresh_token이 없어도 기존처럼 동작한다.
3. 저장소 ID `1495895085`와 원격, 프로젝트 링크, 외부 워크플로 참조를 대조한다. 피드와 ZIP 주소는 게시 워크플로가 `scripts/UpdateRelease.swift`의 `plan`으로 계산한다. 게시 워크플로는 저장소 ID와 허용된 전체 이름을 함께 확인한다. 기존 경로의 재사용은 피한다.
4. 이전 피드 주소에서 새 피드와 자산까지 실제로 내려받고 서명이 확인되는지 검증한다. 전환 빌드는 각 번들에 지정된 피드 한 곳만 요청한다. 이전 URL이 작동하지 않거나 전환 빌드를 건너뛴 0.5.9·0.5.10 사용자는 검증된 새 설치본을 직접 전달하는 경로가 필요하다. 새 피드가 기존 앱에 자동으로 적용된다고 가정하지 않는다.
5. 실패하면 게시를 중단하고 이전 이름의 사용 가능 여부부터 확인한다. 동일 등록과 저장소의 이름, 원격, 안내 이름, 링크를 원복한다. 이전 주소를 재확보할 수 없으면 기존 앱을 보존하고 별도 설치 경로를 안내한다. 이미 전달된 업데이트보다 높은 빌드 번호로 복구본을 다시 검증한다.

이전 서명본과 공증 자료는 당시의 태그와 검증 도구로 확인한다. 이름이 바뀐 번들은 별도 빌드로 서명과 공증을 새로 받아야 한다. 배포 전에 격리된 Mac에서 기존 설치본을 업데이트하여 실제 설치 파일명, 재실행, 키체인 재인증 여부와 기존 환경설정·기록을 확인한다. 같은 번들 ID를 쓰는 두 버전을 동시에 실행하지 않는다.

## 기본 오프라인 확인

저장소 루트에서 아래 검사를 실행할 수 있다. 외부 패키지와 실제 키가 필요 없다. 아래 `Git Desk.app` 예시는 이전 이름으로 서명된 0.5.8 자료다. 마지막 인수로 기존 Developer ID 서명 앱을 지정하면 임시 복사본의 서명 검사와 리소스 변조 거부까지 확인한다.

```sh
swift test --disable-automatic-resolution
bash scripts/test-update.sh
bash scripts/test-update.sh 'build/developer-id-0.5.8/Git Desk.app'
```

`test-update.sh`는 피드·ZIP 주소 계산, 소스 커밋·이전 빌드 검사, appcast 구조 검사를 실제 키 없이 확인한다. main CI와 게시 워크플로에서도 실행한다. 테스트 XML의 서명 자리는 형식 검사용 가짜 데이터다. 이 검사로 실제 Sparkle 서명이나 설치 성공을 판단할 수 없다.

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

- 피드와 ZIP은 위 표의 지정된 HTTPS 주소 쌍만 허용한다. 경로가 바뀌어도 피드와 ZIP의 서명 검사를 끄지 않는다.
- 저장소를 공개하면 소스와 이력, 공개 범위에 포함되는 이슈·PR·워크플로 기록도 외부에서 볼 수 있다. 민감 정보가 없는지 점검한다.
- 서명·공증·업데이트 서명은 GitHub Actions의 `acent-project-release` 환경에서만 한다(#60). 환경 비밀값은 대표님이 승인한 작업에만 전달되고 로그에 찍히지 않는다. 서명용 Mac을 Actions 러너로 등록하지 않는다.
- Sparkle 개인키의 원본은 서명용 Mac 키체인의 `git-desk-updates` 항목이고, 환경 비밀값은 그 사본이다. [Sparkle 키 관리](https://sparkle-project.org/documentation/)에 따라 원본을 따로 보관한다.
- 게시 자동화는 2026-12-16에 켰다(#52). 워크플로는 아래 설정이 모두 있을 때만 실행된다. 하나라도 지우면 태그를 푸시해도 작업이 건너뛰어진다. ACENT Project의 업무용 PAT는 사용하지 않는다.

| 설정 | 값 |
|---|---|
| 저장소 변수 | `ACENT_PROJECT_UPDATES_ENABLED=true`. 지우거나 `false`로 바꾸면 게시가 멈춘다. |
| 환경 `acent-project-release` | 필수 승인자 대표님, 관리자 우회 불가. `v0.*` 태그(게시)와 `main`(드라이런)에서만 실행한다. 환경 변수 `ACENT_PROJECT_UPDATE_PUBLIC_KEY`는 설치된 앱에 들어 있는 Sparkle 공개키와 같은 값이다. |
| 태그 규칙 | `refs/tags/v0.*`는 저장소 관리자만 만들 수 있고, 누구도 옮기거나 지울 수 없다. 공개된 태그를 다시 쓰지 않는다. |
| main 규칙 | PR과 필수 검사 `macos`를 거쳐야 병합된다. |

### 환경 비밀값

| 이름 | 내용 |
|---|---|
| `ACENT_PROJECT_DEVELOPER_ID_P12` | Developer ID Application: ACENT Co., Ltd. (88UAF8RKTZ) 인증서와 개인키를 내보낸 `.p12`의 base64 |
| `ACENT_PROJECT_DEVELOPER_ID_PASSWORD` | 그 `.p12`의 내보내기 암호 |
| `ACENT_PROJECT_NOTARY_KEY` | App Store Connect API 키 `.p8` 파일 내용 |
| `ACENT_PROJECT_NOTARY_KEY_ID` | 그 API 키의 Key ID |
| `ACENT_PROJECT_NOTARY_ISSUER_ID` | App Store Connect Issuer ID |
| `ACENT_PROJECT_SPARKLE_PRIVATE_KEY` | Sparkle `generate_keys --account git-desk-updates -x`로 내보낸 EdDSA 개인키 |

서명용 Mac의 터미널에서 `bash scripts/set-release-secrets.sh`를 실행하면 여섯 값을 한 번에 등록한다. 미리 준비할 것은 두 가지다. 키체인 접근에서 내보낸 `.p12`, 그리고 App Store Connect에서 받은 API 키 `.p8`과 Issuer ID다. 스크립트는 값을 화면에 출력하지 않는다. 먼저 `.p12`에 위 인증서와 개인키가 들어 있는지, Apple이 API 키를 받아들이는지, 키체인의 Sparkle 개인키가 설치된 앱의 공개키(`ACENT_PROJECT_UPDATE_PUBLIC_KEY`)와 짝이 맞는지 확인한다. 셋 다 통과해야 등록하므로 확인 단계에서 멈추면 아무 값도 바뀌지 않는다. 꺼낸 Sparkle 개인키 임시 파일은 끝나면 지운다. 인증서가 만료되거나(2028-01-14) 키를 바꿀 때도 같은 스크립트를 쓴다.

## 배포 순서

1. **버전 올리기.** 버전 올리기 PR을 먼저 만들고 그 PR 번호를 N으로 쓴다. `Resources/Info.plist`의 `CFBundleShortVersionString`을 `0.M.N`, `CFBundleVersion`을 N으로 맞춰 main에 병합한다. M은 새 기능이 들어간 배포에서 1 올리고, 버그 수정만 있으면 그대로 둔다. PR 번호는 늘어나기만 하므로 N은 공개된 마지막 빌드보다 크다.
   - **0.6 전환:** 0.5.11 이하 설치본은 `0.5.N`만 받는다. 둘째 자리를 받는 정책이 든 첫 빌드는 `0.5.N`으로 내고, M은 그다음 배포부터 올린다(#78). 그 사이에 업데이트하지 않은 사용자는 새 버전을 직접 내려받아야 한다.
2. **드라이런(선택).** main에서 `gh workflow run update-release.yml --ref main`으로 *ACENT Project release*를 실행한다. 승인하면 빌드부터 공증, appcast 검증까지 하고 게시하지 않는다. 결과 파일은 7일 동안 아티팩트로 남는다.
3. **태그 푸시.** 관리자가 그 main 커밋에 `v0.M.N` 태그를 만들어 푸시한다(`git tag v0.M.N && git push origin v0.M.N`).
4. **승인.** 워크플로가 `acent-project-release` 환경 승인을 기다린다. 대표님이 Actions 실행 화면에서 **Review deployments → Approve and deploy**를 누른다. 에이전트는 대신 누르지 않는다.
5. **자동 게시.** `scripts/release.sh`가 테스트, 빌드, Developer ID 서명(Hardened Runtime, 보안 타임스탬프), Apple 공증과 티켓 첨부, Gatekeeper 검사, Sparkle 서명 appcast 생성과 검증을 한다. 모두 통과하면 ZIP과 `appcast.xml` 두 파일로 릴리스를 만들고 최신 릴리스로 공개한다. 릴리스 노트는 GitHub가 PR 목록으로 만들며 공개 뒤 고칠 수 있다.
6. 설치된 앱은 6시간 안에 새 버전을 확인하고, 있으면 사이드바 아래에 업데이트 표시를 켠다. **업데이트 확인…**을 누르면 바로 조회한다.

워크플로는 다음을 확인하고 하나라도 다르면 게시하지 않는다.

- 태그가 `v`와 `Info.plist` 버전을 합친 값과 같고, 태그 커밋이 main에 포함되며, 같은 태그의 릴리스가 아직 없다.
- 이전 빌드는 공개된 `v0.M.N`(M은 5 이상) 가운데 가장 큰 N(최소 9)이다.
- 서명된 앱의 번들 ID, 버전, 소스 커밋, 이전 빌드, 피드 주소, 공개키가 맞다.
- 업데이트 정책 키가 맞다. `SURequireSignedFeed`, `SURequireFeedBundleIdentifier`, `SUVerifyUpdateBeforeExtraction`, `SUEnableAutomaticChecks`는 켜고, `SUAutomaticallyUpdate`, `SUAllowsAutomaticUpdates`는 끈다.
- 앱과 Sparkle 구성품 전체의 서명, 공증 티켓, Gatekeeper 판정, appcast 서명과 ZIP 서명이 맞다.

### 실패했을 때

- 게시 단계 전에 실패하면 아무것도 공개되지 않는다. 공증 지연이나 네트워크 오류처럼 코드와 무관한 실패는 같은 실행을 **Re-run**한다.
- 공증이 거절되면 로그에 Apple 제출 ID와 거절 사유가 남는다.
- 코드나 설정을 고쳐야 하면, 태그는 옮기거나 지울 수 없으므로 수정 PR을 병합한 뒤 다음 빌드 번호로 다시 배포한다.
- 공개된 릴리스는 덮어쓰지 않는다. 문제가 있으면 고친 버전을 더 높은 빌드 번호로 배포한다.
