# Git Desk 자동 업데이트

## 전환 순서

기존 0.5.8까지는 앱에서 업데이트를 확인할 수 없다. 최초 업데이트 지원 빌드는 0.5.9 이상으로 따로 설치한다. 일반 개발 빌드와 기존 CI 산출물에는 업데이터가 포함되지 않는다. `scripts/make-app.sh --install`은 기존 앱을 교체하므로 릴리스나 전환에 사용하지 않는다.

업데이트 지원 빌드는 실행 중 6시간 간격으로 새 버전을 확인하고, 앱 메뉴의 **업데이트 확인…**으로도 조회할 수 있다. 자동 다운로드와 무인 설치를 끈다. 사용자가 업데이트를 선택하면 Sparkle이 서명 검증과 교체, 재실행을 담당한다. 업데이트 서버에는 GitHub 업무용 로그인 정보를 보내지 않는다.

## 기본 오프라인 확인

저장소 루트에서 아래 검사를 실행할 수 있다. 외부 패키지와 실제 키가 필요 없다. 마지막 인수로 기존 Developer ID 서명 앱을 지정하면 임시 복사본의 서명 검사와 리소스 변조 거부까지 확인한다.

```sh
swift test --disable-automatic-resolution
bash scripts/test-update.sh
bash scripts/test-update.sh 'build/developer-id-0.5.8/Git Desk.app'
bash scripts/prepare-update.sh plan acent-labs/git-desk v0.5.9 8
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

`scripts/test-signed-update.sh`는 이미 서명된 0.5.9와 0.5.10 QA 자료를 입력받는다. 키체인에 접근하거나 앱을 실행·설치하지 않는다. 검사 앱의 식별자는 `app.git-desk.mac.sparkle-test`이며 정식 릴리스 검증기에 넣으면 거부된다.

```sh
bash scripts/test-signed-update.sh "/path/to/old/Git Desk.app" "/path/to/appcast.xml" "/path/to/Git-Desk-0.5.10-macOS.zip"
```

기존 앱의 Developer ID 서명을 먼저 검사한다. 기존 앱에 내장된 공개키로 Sparkle 2.11.0이 생성한 XML 서명을 검증한 후 버전·번들·다운로드 주소·파일 크기·ZIP 서명을 확인한다. 이후 임시 디렉터리에 압축을 풀어 새 번들의 내부 코드 서명과 공개키도 확인한다. 서명 누락, XML 뒤에 붙인 데이터, 같은 길이의 XML·ZIP 변조, 같은 빌드 재사용, 다른 기준 앱을 거부하는지 확인한다. 이 절차는 로컬 검증 도구를 사용한다. 실행 중인 제품에서의 검증과 설치는 Sparkle에 맡긴다.

## 공개 전 준비

- 배포 예정 주소는 `https://github.com/acent-labs/git-desk/releases/latest/download/appcast.xml`이다. 앱과 릴리스 도구 모두 이 저장소의 지정된 HTTPS 경로만 허용한다. 저장소 공개 여부나 게시 상태를 이 문서에서 보증하지 않는다.
- 저장소를 공개하면 소스와 이력, 공개 범위에 포함되는 이슈·PR·워크플로 기록도 외부에서 볼 수 있다. 전환 전 민감 정보와 공개 가능 범위를 점검하고 별도로 승인받는다.
- Developer ID Application과 공증 프로필 및 Sparkle 개인키가 있는 서명용 Mac은 공개 저장소의 Actions 러너로 등록하지 않는다. 서명용 계정은 `git-desk-updates`다. [Sparkle 키 관리](https://sparkle-project.org/documentation/)에 따라 키의 보관과 복구는 별도 관리한다. 개인키를 저장소·로그·Actions에 넣지 않는다.
- 게시 자동화는 기본적으로 꺼져 있다. 공개 전환, 보호된 main과 태그, `git-desk-release` 환경의 필수 검토, 검증용 공개키 변수 `GIT_DESK_UPDATE_PUBLIC_KEY`와 게시 승인이 갖춰진 뒤에만 `GIT_DESK_UPDATES_ENABLED`를 활성화한다. Git Desk의 업무용 PAT는 사용하지 않는다.

## 공증 전 로컬 준비와 검토

인자 없는 기본 실행은 0.5.9 시험본만 만든다. 캐시한 공식 Sparkle 2.11.0 배포본을 사용하고 Swift 패키지를 원격에서 해석하지 않는다. SDK 기본 경로는 `build/isolated-sparkle-2.11.0/sdk/Sparkle-2.11.0.tar.xz`이며 `GIT_DESK_SPARKLE_ARCHIVE`로 다른 로컬 사본을 지정할 수 있다. 배포본이 없거나 체크섬이 다르면 중단한다.

| 단계 | 실행 형식 | 결과와 외부 통신 |
|---|---|---|
| 계획 | `bash scripts/prepare-update.sh plan acent-labs/git-desk v0.5.9 8` | 버전과 주소 형식만 계산한다. |
| 로컬 | `bash scripts/prepare-update.sh` 또는 `bash scripts/prepare-update.sh local acent-labs/git-desk v0.5.9 8` | `app.git-desk.mac.sparkle-test`로 테스트·빌드하고 임시 서명한다. 타임스탬프를 명시적으로 끄며 외부 제출 없이 종료한다. |
| 정식 후보 | `bash scripts/prepare-update.sh candidate REPO TAG PREVIOUS_BUILD` | 사용자 확인 후 Developer ID 보안 타임스탬프 요청이 발생한다. ZIP을 만든 후 **공증 제출 없이** 종료한다. |
| 재검사 | `python3 -B scripts/notary_review.py check TAG ZIP_SHA256` | 검토본의 파일·서명·기준 커밋을 다시 대조한다. 전송이나 앱 실행은 없다. |

기존 일괄 실행 모드인 `approved-release`는 거부한다. `GIT_DESK_RELEASE_APPROVED`를 지정해도 외부 요청을 승인할 수 없다. 일반 개발용 `make-app.sh`나 설치 옵션은 사용하지 않는다.

### 검토 자료

검토 경로는 `build/notary-review/TAG/ZIP_SHA256/`이다. 기존 경로는 덮어쓰지 않는다. 로컬 시험본은 `preview.zip`, 정식 후보는 `notarize.zip`이다. 각 ZIP을 다시 풀어 앱과 Sparkle, 두 XPC, Autoupdate, Updater.app을 검증하고 나서 `review.json`과 콘솔에 경로·바이트 수·SHA-256·버전·이전 빌드·커밋·작업 트리 상태·번들 ID·서명 결과를 남긴다. 검토 파일은 승인 증표가 아니다. 임시 서명본과 QA 식별자는 제출 자격이 없다.

태그와 SHA-256은 검토자가 **실제로 검토한 사본의 값**을 사용한다. 절차가 달라지거나 ZIP을 다시 만들면 새로운 검토가 필요하다. 제출 전 본인이 직접 입력해야 하는 승인 문구를 에이전트에 맡기거나 자동 입력하지 않는다. 검토 기록이나 승인에 개인키, 프로필의 인증 내용, 토큰을 넣지 않는다.

### 외부 통신이 있는 세 단계

1. **타임스탬프 승인.** 로컬 `HEAD`와 일치하는 검토된 태그, 깨끗한 작업 트리, 승인된 공개키 파일 경로 `GIT_DESK_UPDATE_PUBLIC_KEY_FILE` 및 공식 배포본을 준비한다. 정식 후보 명령은 사용자 터미널에서 `TIMESTAMP`와 태그·커밋을 확인한 후에만 ACENT Developer ID Application으로 서명한다. Apple의 시각 인증 서비스와 통신한다. 정식 앱은 `app.git-desk.mac`, 팀은 `88UAF8RKTZ`이며 모든 구성품에 Hardened Runtime과 보안 타임스탬프를 요구한다. 이 단계에서는 공증 프로필이 필요 없다.
2. **Apple 공증 제출 승인.** 승인된 공증 프로필의 이름만 `GIT_DESK_NOTARY_PROFILE`로 제공한다. 기존 프로필 사용 승인과 새 인증 수단 설정 승인은 분리한다. 사용자가 별도 명령 `python3 -B scripts/notary_review.py submit TAG ZIP_SHA256`을 선택하고, 재검사 결과와 전송 대상을 대조한 후 터미널에 `SUBMIT`과 해당 태그·해시 전체를 직접 입력해야 한다. CI·파이프·불일치·취소는 거부한다. 제출 대상은 검토한 ZIP과 바이트가 같은 임시 사본이다. 서명된 앱과 포함된 리소스가 Apple로 전송된다. 승인 시에도 제출 결과만 기록하고 멈춘다.
3. **티켓 첨부·최종 패키징 승인.** 동일 해시·태그의 시도 기록과 유효한 제출 ID의 `Accepted` 결과가 있을 때만 `python3 -B scripts/notary_review.py finalize TAG ZIP_SHA256`으로 진행한다. `GIT_DESK_SPARKLE_ARCHIVE`를 지정하고 `FINALIZE`와 태그·해시를 다시 확인한다. 검토한 ZIP은 보존하고 임시로 푼 앱에 티켓을 첨부한다. 이 단계에서 Apple 서비스 및 Sparkle 전용 서명 키를 사용한다. Gatekeeper, 서명 및 티켓을 검증한 새 ZIP과 서명된 appcast.xml을 `build/updates/TAG/`에 남기고 파일별 새 해시를 출력한다. 자동 게시하지 않는다.

제출 전에 `submit-attempt.json`을 한 번만 생성한다. 성공 시 `accepted.json`, 유효한 제출 ID가 있는 거절 시 `not-accepted.json`을 남긴다. 응답 유실·통신 오류·불완전한 JSON·중단 시 같은 해시를 자동 재시도하지 않는다. 시도 기록을 지우지 말고 별도 승인 후 Apple에서 제출 ID와 처리 결과를 대조한다. 이 도구는 불명확한 접수의 수동 복구를 자동화하지 않는다.

### 게시와 설치는 별도 승인

- 일반 커밋과 브랜치 푸시는 개발 CI만 수행한다. 검토된 main의 보호된 `v0.5.N` 태그를 사용한다. 0.5.9 초안을 보존하기 위해 첫 공개 업데이트의 이전 빌드는 9로 정한다. 이후에는 9와 기존 정식 빌드 중 가장 큰 값을 사용한다. 서명된 앱에 기록된 소스 커밋과 이전 빌드가 태그 커밋 및 이 기준과 일치해야 게시할 수 있다. 기존 ZIP과 시험용 버전은 게시하지 않는다.
- 최종 ZIP과 XML의 해시를 검토한 다음 저장소 공개, 태그 푸시, 릴리스 초안 업로드를 각각 승인한다. 공개 저장소에서 보호된 태그 푸시 또는 같은 태그를 지정한 수동 실행으로 게시 검사가 시작될 수 있다. 초안이 없거나 검증이 실패하면 게시되지 않는다. 활성화된 게시 워크플로는 환경 승인과 검증 후 바로 최신 릴리스로 공개할 수 있다. 이 단계의 승인에는 게시 결과까지 포함해야 한다.
- 최초 업데이트 지원 앱의 설치·기존 앱 교체와 실제 버전 간 업데이트 검증은 별도 승인을 받는다.

### 오프라인 회귀 검사

`python3 -B scripts/test_notary_review.py`는 별도 임시 작업 폴더와 모의 서명·공증 응답으로 승인 및 제출 경계를 검증한다. 실제 Apple 도구나 자격증명을 호출하지 않는다. `bash scripts/test-update.sh`에도 이 검사가 포함된다.

오류가 발생하면 게시를 중지한다. 기존 릴리스를 덮어쓰지 않고 마지막 정상 소스에 더 높은 빌드 번호를 부여해 다시 서명·공증한다.
