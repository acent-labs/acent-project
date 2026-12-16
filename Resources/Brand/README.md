# ACENT Project 브랜드 원본

앱 아이콘과 워드마크의 원본입니다. 앱에 들어가는 파일은 아래 스크립트로 만들고 커밋합니다.

```sh
pip install cairosvg pillow
python3 scripts/brand/build_brand_assets.py
```

| 원본 | 만들어지는 파일 | 쓰는 곳 |
| --- | --- | --- |
| `icon/foreground-all-in-one.svg` | `Resources/AppIcon.iconset/*.png` | `make-app.sh`, `sparkle-bundle.sh`가 `iconutil`로 `AppIcon.icns` 생성 |
| `wordmark/acent-project-light.svg` | `Sources/GitDesk/Views/WordmarkGlyphs.swift` | 사이드바 상단, 연결 화면 |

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

- ACENT: 공식 워드마크 경로입니다(`acent-labs/design-system`). 밝은 바탕에서는 Dark `#292C2F`, 어두운 바탕에서는 White `#FFFFFF`를 씁니다. 둘 다 공식 변형입니다.
- PROJECT: Conthrax SemiBold 대문자이며 높이는 ACENT와 같습니다. 자간은 0.05em이고 ACENT 뒤에 한 칸을 띄웁니다. 색은 Acent Blue `#9DADC0`입니다. ACENT OS 워드마크와 같은 규칙입니다.
- 생성 스크립트는 다시 그린 경로를 원본 SVG와 픽셀로 비교하고, 다르면 실패합니다.
