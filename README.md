# Git Desk (갓데스크)

GitHub 저장소와 Projects 를 한 창에서 보는 맥 네이티브 앱 (SwiftUI, macOS 14 이상).

## 기능

- **현황·팔로업**: 리뷰 요청 PR, 내 PR 조치 필요(CI 실패·변경 요청·충돌), 기한 지남, CI 실패 저장소, 7일 안 마감, 담당자 없음·14일 이상 멈춤, 즐겨찾는 저장소
- **저장소**: 개인 + 소속 조직 저장소 전체, 검색·소유자·공개 범위·정렬 필터, PR·이슈·GitHub Actions 실행 기록, 연결된 프로젝트
- **프로젝트 (Projects v2)**: 보드 · 표 · 간트 · 인사이트, 저장소·담당자 필터, 항목 상세 시트
- **인사이트 추이**: GitHub API 가 과거 추이를 주지 않으므로 앱이 매일 `~/Library/Application Support/GitDesk/snapshots.json` 에 기록을 쌓아 그립니다.

### 프로젝트 상태 변경

상태별 보드에서 카드를 다른 상태 열에 놓거나 항목 상세의 ‘상태’ 메뉴에서 새 값을 선택하면 GitHub에 바로 반영합니다. 우선순위 등 다른 필드로 묶은 보드에서는 드래그로 상태를 변경할 수 없습니다. 상태 필드가 명확하고 편집 권한이 있는 프로젝트에서만 변경할 수 있습니다.

저장 후 GitHub에서 다시 읽은 결과가 보드·표·인사이트에 표시됩니다. 재조회까지 실패하면 직전 데이터를 유지합니다. 새로고침으로 상태를 확인한 뒤 다시 시도하세요. PR과 CI 기능은 계속 조회 전용입니다.

<details>
<summary>예시 화면 · 보드와 상세에서 상태 변경</summary>

![완료 열로 옮긴 카드](docs/status-board.png)

<img src="docs/status-detail.png" alt="우선순위와 구분된 상태 메뉴" width="440">

</details>

## 인증

1. `gh` CLI 로그인 (`gh auth login`) 이 있으면 그대로 씁니다.
2. 없으면 설정(⌘,)에서 개인 토큰을 넣으면 키체인에 저장합니다.

GitHub CLI와 classic 토큰으로 Projects를 조회하려면 `read:project`, 상태를 변경하려면 `project` 스코프와 해당 프로젝트의 편집 권한이 필요합니다. 권한을 바꾼 뒤 설정에서 다시 연결하세요.

## 빌드

```sh
./scripts/make-app.sh            # build/Git Desk.app 생성
./scripts/make-app.sh --install  # /Applications 에 설치
```

Xcode 로 열려면 `open Package.swift`. 개발 중 실행은 `swift run`.

## 코드 구조

- `Sources/GitDesk/Core`: 인증(`Auth`), GitHub 클라이언트, 쿼리, 모델, 상태(`AppStore`), 프로젝트 기한 계산
- `Sources/GitDesk/Views`: 화면 (현황, 저장소, 프로젝트 보드·표·간트·인사이트, 설정)
