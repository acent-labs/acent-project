#!/usr/bin/env python3
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import plistlib
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import uuid
import zipfile

ROOT = Path(__file__).resolve().parents[1]
APP_NAME = "ACENT Project"
APP_BUNDLE = APP_NAME + ".app"
TEAM = "88UAF8RKTZ"
BUNDLE = "app.git-desk.mac"
QA = BUNDLE + ".sparkle-test"
REPO = "acent-labs/git-desk"
RENAMED_REPO = "acent-labs/acent-project"
ARCHIVE_NAMES = {REPO: "Git-Desk", RENAMED_REPO: "ACENT-Project"}
NAMES = {"local": "preview.zip", "candidate": "notarize.zip"}


class Rejected(Exception):
    pass


def require(condition, reason):
    if not condition:
        raise Rejected(reason)


def run(*args, include_diagnostics=False):
    return subprocess.run(args, cwd=ROOT, check=True, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT if include_diagnostics else subprocess.PIPE,
                          stdin=subprocess.DEVNULL).stdout


def sha(file):
    with file.open("rb") as stream:
        return hashlib.sha256(stream.read()).hexdigest()


def save(path, data):
    with path.open("x", encoding="utf-8") as stream:
        json.dump(data, stream, ensure_ascii=False, indent=2, sort_keys=True)
        stream.write("\n")
        stream.flush()
        os.fsync(stream.fileno())


def read(path):
    require(path.is_file() and not path.is_symlink(), "검토 기록이 없거나 링크입니다.")
    return json.loads(path.read_bytes())


def location(tag, digest):
    require(re.fullmatch(r"v0\.5\.[1-9][0-9]{0,3}", tag) and int(tag[5:]) >= 9, "태그 오류")
    require(re.fullmatch("[a-f0-9]{64}", digest), "검토한 ZIP의 소문자 SHA-256 전체가 필요합니다.")
    path = ROOT / "build" / "notary-review" / tag / digest
    require(path.resolve() == path, "검토 경로에 링크를 사용할 수 없습니다.")
    return path


def source(tag, commit, candidate):
    require(re.fullmatch("[a-f0-9]{40}", commit), "커밋 ID 오류")
    require(run("git", "rev-parse", "--verify", "HEAD").decode().strip() == commit, "HEAD 변경")
    dirty = bool(run("git", "status", "--porcelain", "-uall"))
    if candidate:
        require(not dirty, "정식 후보에는 깨끗한 작업 트리가 필요합니다.")
        ref = "refs/tags/" + tag + "^{commit}"
        require(run("git", "rev-parse", "--verify", ref).decode().strip() == commit, "태그 변경")
    return dirty


def unpack(archive, folder):
    with zipfile.ZipFile(archive) as files:
        seen = set()
        for item in files.infolist():
            path = PurePosixPath(item.filename)
            require(path.parts[:1] == (APP_BUNDLE,) and ".." not in path.parts and path not in seen,
                    "ZIP 항목 경로 오류")
            seen.add(path)
            if stat.S_ISLNK(item.external_attr >> 16):
                target = PurePosixPath(files.read(item).decode())
                require(not target.is_absolute() and ".." not in target.parts, "ZIP 외부 링크 거부")
    run("/usr/bin/ditto", "-x", "-k", archive, folder)
    app = folder.resolve(strict=True) / APP_BUNDLE
    require(app.is_dir() and not app.is_symlink(), "앱 번들 누락")
    for entry in app.rglob("*"):
        if entry.is_symlink():
            require(app in entry.resolve(strict=True).parents, "번들 외부 참조 거부")
    return app


def verify_app(app, candidate, build):
    mode = "developer-id" if candidate else "adhoc-test"
    run("/bin/bash", "-c", 'set -euo pipefail; source scripts/sparkle-bundle.sh; verify_sparkle_bundle "$1" "$2"',
        "verify", app, mode)
    if candidate:
        run("/bin/bash", "scripts/verify-update-app.sh", app, build)
    else:
        metadata = run("/usr/bin/codesign", "--display", "--verbose=4", app, include_diagnostics=True)
        require(b"Signature=adhoc" in metadata.splitlines(), "로컬 시험 서명이 아닙니다.")


def inspect(archive, folder, kind, tag, previous, commit, repository):
    require(isinstance(repository, str) and repository in ARCHIVE_NAMES, "지원하지 않는 저장소입니다.")
    require(kind in NAMES, "알 수 없는 준비 모드")
    digest = sha(archive)
    dest = location(tag, digest)
    build = tag[5:]
    require(re.fullmatch("[1-9][0-9]{0,3}", previous) and int(previous) < int(build), "버전 역행")
    candidate = kind == "candidate"
    dirty = source(tag, commit, candidate)
    app = unpack(archive, folder)
    verify_app(app, candidate, build)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    expected = {"CFBundleIdentifier": BUNDLE if candidate else QA,
                "CFBundleName": APP_NAME, "CFBundleExecutable": "ACENTProject",
                "CFBundleDisplayName": APP_NAME if candidate else APP_NAME + " Sparkle Test",
                "CFBundleVersion": build, "CFBundleShortVersionString": tag[1:],
                "GitDeskSourceCommit": commit, "GitDeskPreviousBuild": previous}
    require(all(info.get(k) == v for k, v in expected.items()), "서명된 앱의 식별자·버전·소스 불일치")
    if candidate:
        feed = f"https://github.com/{repository}/releases/latest/download/appcast.xml"
        require(info.get("SUFeedURL") == feed and info.get("SUPublicEDKey")
                and all(info.get(k) is True for k in ("SURequireSignedFeed", "SURequireFeedBundleIdentifier",
                                                       "SUVerifyUpdateBeforeExtraction", "SUEnableAutomaticChecks"))
                and all(info.get(k) is False for k in ("SUAutomaticallyUpdate", "SUAllowsAutomaticUpdates")),
                "업데이트 정책 불일치")
    else:
        require("SUFeedURL" not in info and "SUPublicEDKey" not in info, "오프라인 검토본에 피드 또는 키가 있습니다.")
    return {"schema": 1, "kind": kind, "repository": repository, "tag": tag, "build": build,
            "previous": previous, "commit": commit, "dirty": dirty, "bundle": expected["CFBundleIdentifier"],
            "archive": str((dest / NAMES[kind]).relative_to(ROOT)), "bytes": archive.stat().st_size,
            "sha256": digest, "signature": "Developer ID Application" if candidate else "ad hoc",
            "team": TEAM if candidate else None, "runtime_and_timestamp_verified": candidate,
            "signature_checks": "PASS: app, Sparkle 2.11.0, Autoupdate, Updater.app, Installer.xpc, Downloader.xpc",
            "can_request_notarization": candidate}


def report(data):
    print(json.dumps(data, indent=2, ensure_ascii=False, sort_keys=True), flush=True)
    print("검토 기록", location(data["tag"], data["sha256"]) / "review.json", flush=True)
    if data["kind"] == "local":
        print("로컬 서명 검사 통과 · 시험 ZIP은 Apple 공증 제출 불가", flush=True)


def stage(kind, tag, previous, commit, path, repository=RENAMED_REPO):
    archive = Path(path)
    require(archive.is_file() and not archive.is_symlink(), "일반 ZIP 파일만 허용합니다.")
    with tempfile.TemporaryDirectory() as directory:
        data = inspect(archive, Path(directory) / "contents", kind, tag, previous, commit, repository)
    dest = location(tag, data["sha256"])
    dest.mkdir(parents=True, exist_ok=False)
    target = dest / NAMES[kind]
    with archive.open("rb") as src, target.open("xb") as out:
        shutil.copyfileobj(src, out)
    require(sha(target) == data["sha256"], "복사 중 ZIP 변경")
    save(dest / "review.json", data)
    report(data)


def consent(action, tag, digest):
    require(not os.getenv("CI") and not os.getenv("GITHUB_ACTIONS") and sys.stdin.isatty() and sys.stdout.isatty(),
            "자동화 또는 비대화형 입력으로 승인할 수 없습니다.")
    phrase = f"{action} {tag} {digest}"
    print("Apple 공증 제출" if action == "SUBMIT" else "Apple 티켓 첨부 및 최종 업데이트 서명", flush=True)
    require(input(f"직접 승인하려면 {phrase} 입력: ") == phrase, "승인 불일치")


def submit(dest, archive, data):
    tag, digest = data["tag"], data["sha256"]
    require(data["kind"] == "candidate" and data["can_request_notarization"] is True, "정식 후보만 제출할 수 있습니다.")
    require(not any((dest / name).exists() for name in ("submit-attempt.json", "accepted.json", "not-accepted.json")),
            "이미 제출을 시도했습니다. Apple 접수 여부부터 확인하세요.")
    profile = os.getenv("ACENT_PROJECT_NOTARY_PROFILE", "")
    require(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,79}", profile), "공증 전용 프로필 이름이 필요합니다.")
    consent("SUBMIT", tag, digest)
    original = dest / NAMES["candidate"]
    require(location(tag, digest) == dest and not original.is_symlink() and sha(original) == digest
            and read(dest / "review.json") == data and sha(archive) == digest, "승인 중 검토 대상 변경")
    source(tag, data["commit"], True)
    save(dest / "submit-attempt.json", {"tag": tag, "sha256": digest})
    response = subprocess.run(["/usr/bin/xcrun", "notarytool", "submit", archive,
                               "--keychain-profile", profile, "--wait", "--output-format", "json"],
                              stdin=subprocess.DEVNULL, capture_output=True, cwd=ROOT)
    result = json.loads(response.stdout)
    require(isinstance(result, dict) and isinstance(result.get("id"), str),
            "Apple 제출 ID가 불명확합니다. 재전송하지 말고 접수 여부를 확인하세요.")
    identifier = str(uuid.UUID(result["id"]))
    accepted = response.returncode == 0 and result.get("status") == "Accepted"
    record = {"tag": tag, "sha256": digest, "id": identifier, "status": "Accepted" if accepted else "NotAccepted"}
    save(dest / ("accepted.json" if accepted else "not-accepted.json"), record)
    print("Apple 제출 ID", identifier)
    require(accepted, "Accepted 결과가 없습니다. 후속 처리 중단")
    print("Accepted · 티켓 첨부와 최종 패키징은 별도 단계입니다.")


def finalize(dest, work, data):
    tag, digest = data["tag"], data["sha256"]
    require(read(dest / "submit-attempt.json") == {"tag": tag, "sha256": digest}, "제출 기록 불일치")
    receipt = read(dest / "accepted.json")
    require(receipt["status"] == "Accepted" and receipt["sha256"] == digest and receipt["tag"] == tag
            and str(uuid.UUID(receipt["id"])) == receipt["id"], "승인된 공증 결과가 없습니다.")
    out = ROOT / "build" / "updates" / tag
    require(out.resolve() == out and not out.exists(), "최종 산출물 경로 충돌")
    sdk = work / "sdk"
    package = os.environ.get("ACENT_PROJECT_SPARKLE_ARCHIVE")
    require(package, "검증된 Sparkle 배포본이 필요합니다.")
    run("/bin/bash", "-c", 'set -euo pipefail; source scripts/sparkle-bundle.sh; extract_sparkle "$1" "$2"',
        "extract", package, sdk)
    tool = work / "check"
    run("swiftc", "-parse-as-library", "Sources/ACENTProject/Core/UpdatePolicy.swift", "scripts/UpdateRelease.swift", "-o", tool)
    print("Apple 제출 ID", receipt["id"])
    consent("FINALIZE", tag, digest)
    require(sha(work / "notarize.zip") == digest, "후처리 직전 ZIP이 변경됐습니다.")
    app = work / "contents" / APP_BUNDLE
    verify_app(app, True, data["build"])
    run("/usr/bin/xcrun", "stapler", "staple", app)
    run("/usr/bin/xcrun", "stapler", "validate", app)
    publish = work / "publish"
    publish.mkdir()
    repository = data["repository"]
    archive = publish / f"{ARCHIVE_NAMES[repository]}-{tag[1:]}-macOS.zip"
    run("/usr/bin/ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", app, archive)
    final = work / "roundtrip" / APP_BUNDLE
    run("/usr/bin/ditto", "-x", "-k", archive, final.parent)
    verify_app(final, True, data["build"])
    run("/usr/bin/xcrun", "stapler", "validate", final)
    run("/usr/sbin/spctl", "--assess", "--type", "execute", final)
    run(sdk / "bin/generate_appcast", "--account", "git-desk-updates", "--maximum-deltas", "0",
        "--download-url-prefix", f"https://github.com/{repository}/releases/download/{tag}/", publish)
    feed = publish / "appcast.xml"
    run(tool, "verify", repository, tag, data["previous"], final / "Contents/Info.plist", feed, archive)
    out.mkdir(parents=True, exist_ok=False)
    for file in (archive, feed):
        target = out / file.name
        shutil.copyfile(file, target)
        require(sha(file) == sha(target), "최종 파일 해시 불일치")
        print(sha(target), target)
    if repository == RENAMED_REPO:
        return
    manual = out / "manual" / f"ACENT-Project-{tag[1:]}-macOS.zip"
    manual.parent.mkdir()
    shutil.copyfile(archive, manual)
    require(sha(manual) == sha(archive), "수동 다운로드용 ZIP 해시 불일치")
    print(sha(manual), manual)


def process(action, tag, digest):
    dest = location(tag, digest)
    data = read(dest / "review.json")
    kind = data["kind"]
    require(kind in NAMES and (action == "check" or kind == "candidate"), "시험본은 공증할 수 없습니다.")
    original = dest / NAMES[kind]
    require(original.is_file() and not original.is_symlink(), "원본 ZIP이 없거나 링크입니다.")
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        archive = work / "notarize.zip"
        shutil.copyfile(original, archive)
        require(sha(archive) == digest, "검토한 ZIP의 SHA-256과 다릅니다.")
        current = inspect(archive, work / "contents", kind, tag, data["previous"], data["commit"], data.get("repository"))
        require(current == data, "검토 정보가 일치하지 않습니다.")
        report(current)
        if action == "submit":
            submit(dest, archive, current)
        elif action == "finalize":
            finalize(dest, work, current)


def main(args):
    if len(args) in (6, 7) and args[0] == "stage":
        stage(*args[1:])
    elif len(args) == 3 and args[0] in ("check", "submit", "finalize"):
        process(*args)
    else:
        raise Rejected("사용법: python3 scripts/notary_review.py check|submit|finalize TAG ZIP_SHA256")


if __name__ == "__main__":
    os.umask(0o077)
    os.environ.update(GIT_NO_LAZY_FETCH="1", GIT_OPTIONAL_LOCKS="0")
    try:
        main(sys.argv[1:])
    except Rejected as error:
        sys.exit(str(error))
    except (OSError, EOFError, ValueError, TypeError, KeyError, subprocess.SubprocessError,
            zipfile.BadZipFile, plistlib.InvalidFileException):
        sys.exit("검증 또는 작업 실패. 제출 시도 기록이 있으면 재전송하지 말고 접수 여부를 확인하세요.")
