# Git Desk (갓데스크)

GitHub 저장소와 Projects 를 한 창에서 보는 맥 네이티브 앱 (SwiftUI, macOS 14 이상).

## 1단계: 보기 전용

- **현황·팔로업**: 리뷰 요청 PR, 내 PR 조치 필요(CI 실패·변경 요청·충돌), 기한 지남, CI 실패 저장소, 7일 안 마감, 담당자 없음·14일 이상 멈춤, 즐겨찾는 저장소
- **저장소**: 개인 + 소속 조직 저장소 전체, 검색·소유자·공개 범위·정렬 필터, PR·이슈·GitHub Actions 실행 기록, 연결된 프로젝트
- **프로젝트 (Projects v2)**: 보드 · 표 · 간트 · 인사이트, 저장소·담당자 필터, 항목 상세 시트
- **인사이트 추이**: GitHub API 가 과거 추이를 주지 않으므로 앱이 매일 `~/Library/Application Support/GitDesk/snapshots.json` 에 기록을 쌓아 그립니다.

GitHub 에 쓰는 기능(상태 이동, 승인·병합·코멘트, CI 재실행)은 2단계입니다. 1단계 코드는 GraphQL query 와 REST GET 만 호출합니다.

## 인증

1. `gh` CLI 로그인 (`gh auth login`) 이 있으면 그대로 씁니다.
2. 없으면 설정(⌘,)에서 개인 토큰을 넣으면 키체인에 저장합니다.

Projects 를 읽으려면 `read:project` 스코프가 필요합니다: `gh auth refresh -s read:project`

## 빌드

```sh
./scripts/make-app.sh            # build/Git Desk.app 생성
./scripts/make-app.sh --install  # /Applications 에 설치
```

Xcode 로 열려면 `open Package.swift`. 개발 중 실행은 `swift run`.

## 코드 구조

- `Sources/GitDesk/Core`: 인증(`Auth`), GitHub 클라이언트, 쿼리, 모델, 상태(`AppStore`), 프로젝트 기한 계산
- `Sources/GitDesk/Views`: 화면 (현황, 저장소, 프로젝트 보드·표·간트·인사이트, 설정)
