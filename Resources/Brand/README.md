# ACENT Project 브랜드 원본

앱 아이콘과 워드마크의 원본입니다. 앱에 들어가는 파일은 아래 스크립트로 만들고 커밋합니다.

```sh
pip install cairosvg pillow
python3 scripts/brand/build_brand_assets.py
```

제품명 표기·글꼴을 바꿀 때만 워드마크 원본 SVG부터 다시 만듭니다. Pretendard Variable은 디자인 시스템이 쓰는 공식 배포본(`orioncactus/pretendard`, npm 패키지 `pretendard`의 `dist/public/variable/PretendardVariable.ttf`, OFL)을 씁니다.

```sh
pip install fonttools uharfbuzz
python3 scripts/brand/build_brand_assets.py --product-font PretendardVariable.ttf [--product-text Project]
```

| 원본 | 만들어지는 파일 | 쓰는 곳 |
| --- | --- | --- |
| `icon/foreground-all-in-one.svg` | `Resources/AppIcon.iconset/*.png` | `make-app.sh`, `sparkle-bundle.sh`가 `iconutil`로 `AppIcon.icns` 생성 |
| `wordmark/acent-project-light.svg` (ACENT 공식 경로 + Pretendard 제품명) | `Sources/GitDesk/Views/WordmarkGlyphs.swift` | 사이드바 상단, 연결 화면 |

## 앱 아이콘

- 구성: 흰 면 `#FFFFFF` 위에 겹친 카드(앞 `#EEEBE5`, 뒤 Acent Blue `#9DADC0`)와 이니셜 P(Conthrax SemiBold 윤곽, `#292C2F`)를 올립니다.
- 크기: Icon Composer에서 승인한 대로 전경 그룹을 120% 확대합니다. 카드 도형 폭은 본체의 약 82%입니다.
- `AppIcon.iconset`은 macOS 14~15 아이콘 격자를 따릅니다. 1024 캔버스 안에 824 본체를 두고, 연속 곡률 모서리와 옅은 그림자를 넣습니다. 그림자 수치는 Apple 공식 문서로 확인하지 못해 근사값을 썼습니다.
- `icon/layers/`의 SVG 3장은 Icon Composer에 넣을 전경 레이어입니다. 아래쪽부터 01, 02, 03 순서입니다.

### macOS 26 Liquid Glass 아이콘: Mac에서 직접 할 단계

`.icon` 파일은 Icon Composer(Xcode 26)에서 만듭니다. 이 저장소의 CI에서는 만들 수 없습니다.

1. Icon Composer에 `icon/layers/` SVG 3장을 한 그룹으로 넣습니다. 배경은 Fill: Solid `#FFFFFF`로 정하고, 그룹 Scale은 120%로 둡니다.
2. `Resources/AppIcon.icon`으로 저장해 커밋합니다.
3. 별도 작업에서 `make-app.sh`가 `actool`로 `Assets.car`를 만들도록 연결하고 `CFBundleIconName`을 추가합니다. 기존 `AppIcon.icns`는 macOS 14~15용으로 유지합니다.

## 워드마크

규칙(2026-12-16 대표님 결정): 브랜드는 대문자, 제품은 소문자, 시각적 비중은 브랜드에 둡니다. 표기는 `ACENT Project`입니다.

- ACENT: 공식 워드마크 경로 그대로입니다(`acent-labs/design-system`). 밝은 바탕에서는 Dark `#292C2F`, 어두운 바탕에서는 White `#FFFFFF`를 씁니다. 둘 다 공식 변형입니다.
- Project: Pretendard Variable 1.309, 400 Regular 윤곽입니다. Conthrax는 소문자 디자인이 없어 디자인 시스템의 본문 글꼴을 씁니다. 굵기는 디자인 시스템이 허용하는 400·600 중 가벼운 쪽입니다.
- 크기: 제품명 대문자 높이는 ACENT 높이의 0.83배(소문자 높이 약 0.62배)이고, 기준선은 ACENT 아랫선입니다. `j`의 내림 획만 아래로 내려갑니다.
- 간격: ACENT와 제품명 윤곽 사이를 ACENT 높이의 0.45배로 둡니다. 색은 Acent Blue `#9DADC0`입니다.
- 앱 안 크기는 ACENT 글자 높이로 정합니다. 사이드바는 본문 크기의 62.5%(기본 16pt에서 10pt), 연결 화면은 18pt입니다.
- 디자인 시스템 README는 "제품명도 Conthrax 대문자"라고 적고 있습니다. 이 워드마크는 그 규칙과 다르므로, 다른 제품(ACENT OS·ACENT Workspace)과 맞추려면 디자인 시스템 규칙도 함께 고쳐야 합니다.
- 이전 대문자판(`ACENT PROJECT`, Conthrax)은 git 기록에 남아 있습니다.
- 생성 스크립트는 다시 그린 경로를 원본 SVG와 픽셀로 비교하고, 다르면 실패합니다. 원본 SVG를 다시 만들 때 ACENT 경로는 글자 그대로 옮깁니다.
