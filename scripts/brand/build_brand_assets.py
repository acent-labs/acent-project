#!/usr/bin/env python3
"""ACENT Project 브랜드 자산을 저장소 원본(Resources/Brand)에서 다시 만든다.

만드는 것
- Resources/AppIcon.iconset/*.png : macOS 14~15용 AppIcon.icns 재료 (make-app.sh 가 iconutil 로 묶음)
- Sources/GitDesk/Views/WordmarkGlyphs.swift : 워드마크 경로 데이터
- (--product-font 를 줄 때만) Resources/Brand/wordmark/acent-project-light.svg : 제품명 윤곽을 글꼴에서 다시 뽑는다

필요: Python 3, cairosvg, Pillow. --product-font 를 쓸 때는 fonttools, uharfbuzz 도 필요하다.
(macOS CI 에서는 실행하지 않는다. 결과물을 커밋한다.)
사용:
  python3 scripts/brand/build_brand_assets.py
  python3 scripts/brand/build_brand_assets.py --product-font PretendardVariable.ttf   # 제품명 윤곽부터 다시
"""
import argparse
import io
import re
import sys
from pathlib import Path

import cairosvg
from PIL import Image, ImageChops, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
BRAND = ROOT / "Resources" / "Brand"
ICONSET = ROOT / "Resources" / "AppIcon.iconset"
SWIFT = ROOT / "Sources" / "GitDesk" / "Views" / "WordmarkGlyphs.swift"
WORDMARK = BRAND / "wordmark" / "acent-project-light.svg"

# ---------------------------------------------------------------- 앱 아이콘
# 기준: icon-composer-kit-P-white (전경 도형 폭 = 캔버스의 68%).
# 대표님이 Icon Composer 에서 전경 그룹을 120% 로 확대한 상태를 승인함 → 도형 폭 ≈ 본체의 82%.
# macOS 14~15 아이콘 격자: 1024 캔버스 안 824×824 본체(여백 100).
BODY = 824
ORIGIN = (1024 - BODY) / 2
APPROVED_GROUP_SCALE = 1.2
FOREGROUND_SCALE = BODY / 1024 * APPROVED_GROUP_SCALE
PLATE = "#FFFFFF"
# [미확인] Apple 템플릿의 그림자 수치는 공식 문서로 확인하지 못했다. 옅은 그림자로 근사한다.
SHADOW_OFFSET, SHADOW_BLUR, SHADOW_OPACITY = 10, 9, 0.26


def continuous_rect(x, y, w, h, r):
    """iOS·macOS 아이콘 모서리(연속 곡률)를 근사한 둥근 사각형 경로."""
    a, b, c, d, e = 1.52866483, 1.08849323, 0.86840689, 0.63149399, 0.07491100
    f, g = 0.37282392, 0.16905899
    X, Y = x + w, y + h
    p = [f"M{x + a * r} {y}", f"L{X - a * r} {y}"]
    p.append(f"C{X - b * r} {y} {X - c * r} {y} {X - d * r} {y + e * r}")
    p.append(f"C{X - f * r} {y + g * r} {X - g * r} {y + f * r} {X - e * r} {y + d * r}")
    p.append(f"C{X} {y + c * r} {X} {y + b * r} {X} {y + a * r}")
    p.append(f"L{X} {Y - a * r}")
    p.append(f"C{X} {Y - b * r} {X} {Y - c * r} {X - e * r} {Y - d * r}")
    p.append(f"C{X - g * r} {Y - f * r} {X - f * r} {Y - g * r} {X - d * r} {Y - e * r}")
    p.append(f"C{X - c * r} {Y} {X - b * r} {Y} {X - a * r} {Y}")
    p.append(f"L{x + a * r} {Y}")
    p.append(f"C{x + b * r} {Y} {x + c * r} {Y} {x + d * r} {Y - e * r}")
    p.append(f"C{x + f * r} {Y - g * r} {x + g * r} {Y - f * r} {x + e * r} {Y - d * r}")
    p.append(f"C{x} {Y - c * r} {x} {Y - b * r} {x} {Y - a * r}")
    p.append(f"L{x} {y + a * r}")
    p.append(f"C{x} {y + b * r} {x} {y + c * r} {x + e * r} {y + d * r}")
    p.append(f"C{x + g * r} {y + f * r} {x + f * r} {y + g * r} {x + d * r} {y + e * r}")
    p.append(f"C{x + c * r} {y} {x + b * r} {y} {x + a * r} {y}Z")
    return " ".join(p)


def svg_body(path: Path) -> str:
    text = path.read_text()
    text = re.sub(r"<metadata>.*?</metadata>", "", text, flags=re.S)
    return re.search(r"<svg[^>]*>(.*)</svg>", text, flags=re.S).group(1)


def icon_svgs():
    plate_path = continuous_rect(ORIGIN, ORIGIN, BODY, BODY, 185.4)
    plate = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">'
             f'<path d="{plate_path}" fill="{PLATE}"/></svg>')
    s = FOREGROUND_SCALE
    foreground = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">'
                  f'<g transform="translate(512 512) scale({s:.6f}) translate(-512 -512)">'
                  f'{svg_body(BRAND / "icon" / "foreground-all-in-one.svg")}</g></svg>')
    return plate, foreground


def render(svg: str, px: int) -> Image.Image:
    data = cairosvg.svg2png(bytestring=svg.encode(), output_width=px, output_height=px)
    return Image.open(io.BytesIO(data)).convert("RGBA")


def icon(px: int) -> Image.Image:
    plate_svg, foreground_svg = icon_svgs()
    k = px / 1024
    plate = render(plate_svg, px)
    alpha = plate.getchannel("A").point(lambda v: int(v * SHADOW_OPACITY))
    shadow = Image.new("RGBA", (px, px), (0, 0, 0, 0))
    shadow.putalpha(alpha)
    moved = Image.new("RGBA", (px, px), (0, 0, 0, 0))
    moved.paste(shadow, (0, round(SHADOW_OFFSET * k)))
    moved = moved.filter(ImageFilter.GaussianBlur(max(0.4, SHADOW_BLUR * k)))
    out = Image.alpha_composite(moved, plate)
    return Image.alpha_composite(out, render(foreground_svg, px))


def build_iconset():
    ICONSET.mkdir(parents=True, exist_ok=True)
    for old in ICONSET.glob("*.png"):
        old.unlink()
    for base in (16, 32, 128, 256, 512):
        for factor, suffix in ((1, ""), (2, "@2x")):
            icon(base * factor).save(ICONSET / f"icon_{base}x{base}{suffix}.png", optimize=True)


# ---------------------------------------------------------------- 워드마크
TOKEN = re.compile(r"[MmLlHhVvCcZz]|-?(?:\d+\.\d*|\.\d+|\d+)(?:[eE][-+]?\d+)?")


def absolute_segments(d: str, dx=0.0, dy=0.0):
    """SVG 경로(d)를 절대 좌표 M/L/C/Z 로 바꾼다. 쓰이는 명령: M L H V C Z (대소문자)."""
    tokens = TOKEN.findall(d)
    out, i, cmd = [], 0, None
    x = y = sx = sy = 0.0
    def num():
        nonlocal i
        v = float(tokens[i]); i += 1; return v
    while i < len(tokens):
        if tokens[i].isalpha():
            cmd = tokens[i]; i += 1
            if cmd in "Zz":
                out.append(("Z",)); x, y = sx, sy
                continue
        rel = cmd.islower()
        c = cmd.upper()
        if c == "M":
            nx, ny = num(), num()
            x, y = (x + nx, y + ny) if rel else (nx, ny)
            sx, sy = x, y
            out.append(("M", x, y))
            cmd = "l" if rel else "L"  # 이어지는 좌표는 선
        elif c == "L":
            nx, ny = num(), num()
            x, y = (x + nx, y + ny) if rel else (nx, ny)
            out.append(("L", x, y))
        elif c == "H":
            nx = num(); x = x + nx if rel else nx
            out.append(("L", x, y))
        elif c == "V":
            ny = num(); y = y + ny if rel else ny
            out.append(("L", x, y))
        elif c == "C":
            v = [num() for _ in range(6)]
            if rel:
                v = [v[0] + x, v[1] + y, v[2] + x, v[3] + y, v[4] + x, v[5] + y]
            out.append(("C", *v)); x, y = v[4], v[5]
        else:
            raise ValueError(f"지원하지 않는 명령 {cmd}")
    return [(s[0], *[(v + (dx if j % 2 == 0 else dy)) for j, v in enumerate(s[1:])]) for s in out]


def wordmark_parts():
    text = WORDMARK.read_text()
    text = re.sub(r"<metadata>.*?</metadata>", "", text, flags=re.S)
    groups = re.findall(r"<g([^>]*)>(.*?)</g>", text, flags=re.S)
    parts = {}
    for attrs, inner in groups:
        fill = re.search(r'fill="([^"]+)"', attrs).group(1).upper()
        shift = re.search(r"translate\((-?[\d.]+) (-?[\d.]+)\)\s*$", attrs.split('transform="')[1].rstrip('"')) if "transform" in attrs else None
        dx, dy = (float(shift.group(1)), float(shift.group(2))) if shift else (0.0, 0.0)
        segs = []
        for d in re.findall(r' d="([^"]+)"', inner):
            segs += absolute_segments(d, dx, dy)
        parts[fill] = segs
    return parts["#292C2F"], parts["#9DADC0"]


def bounds(segs):
    """윤곽의 실제 범위 (곡선은 표본으로 계산, 제어점은 제외)."""
    pts, cur = [], (0.0, 0.0)
    for s in segs:
        if s[0] in "ML":
            cur = s[1:3]; pts.append(cur)
        elif s[0] == "C":
            x1, y1, x2, y2, x3, y3 = s[1:]
            for i in range(1, 101):
                u = i / 100
                a, b, c, e = (1 - u) ** 3, 3 * u * (1 - u) ** 2, 3 * u * u * (1 - u), u ** 3
                pts.append((a * cur[0] + b * x1 + c * x2 + e * x3, a * cur[1] + b * y1 + c * y2 + e * y3))
            cur = (x3, y3)
    xs, ys = [x for x, _ in pts], [y for _, y in pts]
    return min(xs), min(ys), max(xs), max(ys)


def fmt(v):
    s = f"{v:.3f}".rstrip("0").rstrip(".")
    return "0" if s in ("-0", "") else s


def encode(segs, ox, oy):
    words = []
    for s in segs:
        words.append(s[0])
        words += [fmt(v - (ox if j % 2 == 0 else oy)) for j, v in enumerate(s[1:])]
    lines, line = [], []
    for w in words:
        line.append(w)
        if len(" ".join(line)) > 100:
            lines.append(" ".join(line)); line = []
    if line:
        lines.append(" ".join(line))
    return "\n".join("        " + l for l in lines)


# 제품명 규칙 (2026-12-16 대표님 결정): 브랜드는 대문자, 제품은 소문자, 시각적 비중은 브랜드에.
# - ACENT: 공식 워드마크 경로 그대로 (색·형태 변경 없음)
# - 제품명: Pretendard (디자인 시스템 본문 글꼴, Conthrax 는 소문자 디자인이 없음), 400 Regular
# - 대문자 높이 = ACENT 높이 × 0.83 (소문자 x높이 ≈ 0.62), 기준선 = ACENT 아랫선
# - ACENT 와 제품명 윤곽 사이 = ACENT 높이 × 0.45, 색 Acent Blue #9DADC0
PRODUCT_TEXT = "Project"
PRODUCT_WEIGHT = 400
PRODUCT_CAP_RATIO = 0.83
PRODUCT_GAP_RATIO = 0.45


def product_from_font(font_path: Path, text: str):
    """글꼴에서 제품명 윤곽을 뽑아 ACENT 와 같은 좌표계의 SVG 경로로 돌려준다."""
    import uharfbuzz as hb
    from fontTools.pens.basePen import BasePen
    from fontTools.pens.svgPathPen import SVGPathPen
    from fontTools.pens.transformPen import TransformPen
    from fontTools.ttLib import TTFont
    from fontTools.varLib import instancer

    acent, _ = wordmark_parts()
    _, top, right, baseline = bounds(acent)
    height = baseline - top
    font = TTFont(font_path)
    if "fvar" in font:
        font = instancer.instantiateVariableFont(font, {"wght": PRODUCT_WEIGHT})
    k = PRODUCT_CAP_RATIO * height / font["OS/2"].sCapHeight

    blob = hb.Blob.from_file_path(str(font_path))
    shaper = hb.Font(hb.Face(blob))
    shaper.set_variations({"wght": PRODUCT_WEIGHT})
    buf = hb.Buffer()
    buf.add_str(text)
    buf.guess_segment_properties()
    hb.shape(shaper, buf, {"kern": True, "liga": True})

    class CubicPen(SVGPathPen):
        _qCurveToOne = BasePen._qCurveToOne  # TrueType 2차 곡선을 3차 곡선(C)으로 바꿔 적는다

    glyphs, order = font.getGlyphSet(), font.getGlyphOrder()
    first = order[buf.glyph_infos[0].codepoint]
    x0 = right + PRODUCT_GAP_RATIO * height - font["hmtx"][first][1] * k
    pen, x = CubicPen(glyphs), 0
    for info, pos in zip(buf.glyph_infos, buf.glyph_positions):
        move = TransformPen(pen, (k, 0, 0, -k, x0 + (x + pos.x_offset) * k, baseline - pos.y_offset * k))
        glyphs[order[info.codepoint]].draw(move)
        x += pos.x_advance
    name = font["name"]
    version = name.getDebugName(5).split(";")[0].replace("Version ", "")
    return pen.getCommands(), f"{name.getDebugName(4)} {version}"


def build_wordmark_svg(font_path: Path, text: str):
    """ACENT 공식 경로(기존 SVG 의 #292C2F 그룹)는 글자 그대로 옮기고, 제품명만 글꼴에서 새로 뽑는다."""
    original = re.sub(r"<metadata>.*?</metadata>", "", WORDMARK.read_text(), flags=re.S)
    acent_group = re.search(r'<g fill="#292C2F".*?</g>', original, flags=re.S | re.I).group(0)
    product_d, source = product_from_font(font_path, text)
    if re.search(r"[^MLHVCZ0-9.\-\s]", product_d):
        raise ValueError("제품명 경로에 지원하지 않는 명령이 있습니다")
    acent, _ = wordmark_parts()
    a = bounds(acent)
    p = bounds(absolute_segments(product_d))
    x, y = min(a[0], p[0]), min(a[1], p[1])
    w, h = max(a[2], p[2]) - x, max(a[3], p[3]) - y
    WORDMARK.write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{fmt(x)} {fmt(y)} {fmt(w)} {fmt(h)}">'
        f'<!-- ACENT = 공식 워드마크 경로. 제품명 = 아래 글꼴 윤곽, 대문자 높이 {PRODUCT_CAP_RATIO}×ACENT, '
        f'간격 {PRODUCT_GAP_RATIO}×ACENT, 기준선 = ACENT 아랫선. scripts/brand/build_brand_assets.py 로 만든다. -->'
        f'{acent_group}<g fill="#9DADC0" data-text="{text}" data-font="{source}" data-weight="{PRODUCT_WEIGHT}">'
        f'<path d="{product_d}"/></g></svg>\n')
    return f"{text} · {source} · {PRODUCT_WEIGHT}"


def build_wordmark():
    acent, product = wordmark_parts()
    a, p = bounds(acent), bounds(product)
    ox, oy = min(a[0], p[0]), min(a[1], p[1])
    width, height = max(a[2], p[2]) - ox, max(a[3], p[3]) - oy
    meta = dict(re.findall(r'data-(text|font|weight)="([^"]+)"', WORDMARK.read_text()))
    product_note = f"\"{meta.get('text', '?')}\" {meta.get('font', '?')} {meta.get('weight', '?')} 윤곽, Acent Blue #9DADC0"
    SWIFT.write_text(f'''// 자동 생성 파일: scripts/brand/build_brand_assets.py 로 다시 만든다. 직접 고치지 않는다.
// 원본: Resources/Brand/wordmark/acent-project-light.svg
import CoreGraphics

enum WordmarkGlyphs {{
    /// 글자 윤곽이 차지하는 크기 (여백 없음, 제품명 내림 획 포함)
    static let size = CGSize(width: {fmt(width)}, height: {fmt(height)})

    /// ACENT 글자 높이. 화면 크기는 이 높이를 기준으로 정한다.
    static let acentHeight: CGFloat = {fmt(a[3] - a[1])}

    /// ACENT: ACENT 공식 워드마크 경로 (acent-labs/design-system)
    static let acent = """
{encode(acent, ox, oy)}
        """

    /// 제품명: {product_note}
    /// 대문자 높이 = ACENT 높이 × {PRODUCT_CAP_RATIO}, 기준선 = ACENT 아랫선, ACENT 와 간격 = ACENT 높이 × {PRODUCT_GAP_RATIO}
    static let product = """
{encode(product, ox, oy)}
        """
}}
''')
    return acent, product, (ox, oy, width, height)


def check_wordmark(acent, product, box):
    """다시 쓴 경로를 원본 SVG와 같은 크기로 그려 픽셀을 비교한다."""
    ox, oy, w, h = box
    def path(segs):
        return " ".join(s[0] + " " + " ".join(fmt(v) for v in s[1:]) for s in segs)
    view = f'viewBox="{ox} {oy} {w} {h}"'
    rebuilt = (f'<svg xmlns="http://www.w3.org/2000/svg" {view}>'
               f'<path fill="#292C2F" d="{path(acent)}"/><path fill="#9DADC0" d="{path(product)}"/></svg>')
    original = WORDMARK.read_text()
    original = re.sub(r"<metadata>.*?</metadata>", "", original, flags=re.S)
    original = re.sub(r'viewBox="[^"]+"', view, original, count=1)
    W = 2000
    H = round(W * h / w)
    def draw(svg):
        image = Image.open(io.BytesIO(cairosvg.svg2png(bytestring=svg.encode(), output_width=W, output_height=H)))
        white = Image.new("RGBA", (W, H), "white")
        return Image.alpha_composite(white, image.convert("RGBA")).convert("RGB")
    diff = ImageChops.difference(draw(rebuilt), draw(original)).convert("L")
    return sum(diff.point(lambda v: 255 if v > 32 else 0).histogram()[255:])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--product-font", type=Path, help="제품명 윤곽을 뽑을 글꼴 (Pretendard Variable)")
    parser.add_argument("--product-text", default=PRODUCT_TEXT, help=f"제품명 표기 (기본 {PRODUCT_TEXT})")
    args = parser.parse_args()
    if args.product_font:
        print(f"wordmark source: {WORDMARK.relative_to(ROOT)} ← {build_wordmark_svg(args.product_font, args.product_text)}")
    build_iconset()
    acent, product, box = build_wordmark()
    diff = check_wordmark(acent, product, box)
    print(f"iconset: {ICONSET.relative_to(ROOT)}")
    print(f"wordmark: {SWIFT.relative_to(ROOT)} size={fmt(box[2])}x{fmt(box[3])} pixels differing from original={diff}")
    if diff:
        sys.exit("워드마크 경로가 원본과 다릅니다.")
