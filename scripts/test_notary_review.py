#!/usr/bin/env python3
import contextlib
import io
import json
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import notary_review as review


class ReviewTests(unittest.TestCase):
    tag = "v0.5.9"
    commit = "a" * 40
    identifier = "12345678-1234-4567-8901-123456789abc"

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.calls = []
        self.dirty = False
        self.valid = True
        self.result = {"status": "Accepted", "id": self.identifier}
        self.rc = 0

        def start(context):
            obj = context.__enter__()
            self.addCleanup(context.__exit__, None, None, None)
            return obj

        start(patch.object(review, "ROOT", self.root))
        start(patch.dict(os.environ, {"ACENT_PROJECT_NOTARY_PROFILE": "mock-profile"}, clear=True))
        start(patch.object(review, "run", side_effect=self.offline))
        self.request = start(patch.object(subprocess, "run", side_effect=self.apple))
        self.output = start(contextlib.redirect_stdout(io.StringIO()))
        self.tty = start(patch.object(review.sys, "stdin", io.StringIO()))
        self.output.isatty = self.tty.isatty = lambda: True
        self.answer = start(patch("builtins.input", return_value=""))
        self.prepare("candidate")

    def offline(self, *args, **options):
        self.calls.append(args)
        if args[0] == "git":
            if args[1] == "status":
                return b"modified" if self.dirty else b""
            return self.commit.encode()
        if args[:3] == ("/usr/bin/ditto", "-x", "-k"):
            with zipfile.ZipFile(args[3]) as z:
                z.extractall(args[4])
            return b""
        if args[0] == "/bin/bash":
            if not self.valid:
                raise subprocess.CalledProcessError(1, args)
            return b""
        if args[0] == "/usr/bin/codesign":
            return b"Signature=adhoc"
        self.fail(f"Unexpected external operation {args[0]}")

    def apple(self, command, **options):
        self.assertEqual(command[:3], ["/usr/bin/xcrun", "notarytool", "submit"])
        self.assertNotEqual(self.archive, command[3])
        self.assertEqual(review.sha(command[3]), self.digest)
        self.assertEqual(command[4:], ["--keychain-profile", "mock-profile", "--wait", "--output-format", "json"])
        self.assertTrue((self.dest / "submit-attempt.json").exists())
        return subprocess.CompletedProcess(command, self.rc, json.dumps(self.result).encode(), b"mock diagnostic")

    def prepare(self, kind, repository=review.REPO, **overrides):
        source = self.root / "fixture.zip"
        info = dict(CFBundleIdentifier=review.BUNDLE if kind == "candidate" else review.QA,
                    CFBundleName="ACENT Project", CFBundleExecutable="ACENTProject",
                    CFBundleDisplayName="ACENT Project" if kind == "candidate" else "ACENT Project Sparkle Test",
                    CFBundleShortVersionString="0.5.9", CFBundleVersion="9",
                    GitDeskSourceCommit=self.commit, GitDeskPreviousBuild="8")
        if kind == "candidate":
            info.update(SUFeedURL=f"https://github.com/{repository}/releases/latest/download/appcast.xml",
                        SUPublicEDKey="mock", SURequireSignedFeed=True,
                        SURequireFeedBundleIdentifier=True, SUVerifyUpdateBeforeExtraction=True,
                        SUEnableAutomaticChecks=True, SUAutomaticallyUpdate=False, SUAllowsAutomaticUpdates=False)
        info.update(overrides)
        with zipfile.ZipFile(source, "w") as z:
            z.writestr("ACENT Project.app/Contents/Info.plist", plistlib.dumps(info))
        review.main(["stage", kind, self.tag, "8", self.commit, str(source), repository])
        self.digest = review.sha(source)
        self.dest = review.location(self.tag, self.digest)
        self.archive = self.dest / review.NAMES[kind]
        self.answer.return_value = f"SUBMIT {self.tag} {self.digest}"

    def invoke(self, command="submit"):
        review.main([command, self.tag, self.digest])

    def blocked(self, action=None):
        with self.assertRaises((review.Rejected, OSError, ValueError, subprocess.CalledProcessError, EOFError)):
            (action or self.invoke)()
        self.request.assert_not_called()

    def testStageAndCheckDoNotTransmitOrRequireProfile(self):
        os.environ.clear()
        self.invoke("check")
        self.request.assert_not_called()
        self.answer.assert_not_called()
        info = review.read(self.dest / "review.json")
        self.assertEqual(info["sha256"], self.digest)
        self.assertEqual(info["bytes"], self.archive.stat().st_size)
        self.assertEqual(info["team"], review.TEAM)
        self.assertTrue(info["runtime_and_timestamp_verified"])
        self.assertNotIn("mock-profile", self.output.getvalue())

    def testLocalPreviewIsNeverEligible(self):
        self.prepare("local")
        self.invoke("check")
        self.blocked()
        self.blocked(lambda: self.invoke("finalize"))
        self.answer.assert_not_called()

    def testDefaultLocalReviewUsesCurrentRepository(self):
        self.prepare("local")
        with tempfile.TemporaryDirectory() as tmp, patch.object(review, "ROOT", Path(tmp).resolve()):
            review.stage("local", self.tag, "8", self.commit, self.archive)
            record = review.read(review.location(self.tag, self.digest) / "review.json")
            self.assertEqual(record["repository"], "acent-labs/acent-project")
            self.assertFalse(record["can_request_notarization"])
        self.request.assert_not_called()

    def testRenamedAppMustKeepItsIdentityAndExpectedNames(self):
        for key, value in [("CFBundleIdentifier", "app.acent-project.mac"),
                           ("CFBundleExecutable", "GitDesk"),
                           ("CFBundleDisplayName", "ACENT Project Sparkle Test"),
                           ("CFBundleName", "Git Desk")]:
            with self.subTest(key=key):
                self.blocked(lambda: self.prepare("candidate", **{key: value}))

    def testMissingActionHashOrProfile(self):
        for args in [[], ["submit", self.tag], ["approved-release", self.tag, self.digest],
                     ["submit", self.tag, "a" * 63], ["submit", "../outside", self.digest]]:
            self.blocked(lambda: review.main(args))
        os.environ.clear()
        self.blocked()
        self.answer.assert_not_called()

    def testRepositoryMustMatchSignedFeedAndReviewRecord(self):
        self.blocked(lambda: self.prepare("candidate", "acent-labs/other"))
        self.blocked(lambda: self.prepare("candidate", review.RENAMED_REPO,
                                         SUFeedURL=f"https://github.com/{review.REPO}/releases/latest/download/appcast.xml"))
        meta = self.dest / "review.json"
        data = review.read(meta)
        data["repository"] = review.RENAMED_REPO
        meta.write_text(json.dumps(data))
        self.blocked()
        self.answer.assert_not_called()

    def testCannotApproveByEnvironmentOrPipe(self):
        os.environ["ACENT_PROJECT_RELEASE_APPROVED"] = self.tag
        os.environ["CI"] = "true"
        self.blocked()
        del os.environ["CI"]
        self.tty.isatty = lambda: False
        self.blocked()
        self.answer.assert_not_called()

    def testConsentMustMatchTagAndArchive(self):
        for answer in ["", "yes", self.tag, self.digest, f"SUBMIT v0.5.10 {self.digest}", f"SUBMIT {self.tag} " + "0" * 64]:
            self.answer.return_value = answer
            self.blocked()
        self.answer.side_effect = EOFError()
        self.blocked()

    def testPathTraversalSymlinkAndDuplicateStageAreRefused(self):
        for name in ["../outside", "Other.app/Contents/file", "Git Desk.app/Contents/file", "/absolute"]:
            invalid = self.root / "invalid.zip"
            with zipfile.ZipFile(invalid, "w") as z:
                z.writestr(name, b"fixture")
            self.blocked(lambda: review.unpack(invalid, self.root / "expanded"))
        self.blocked(lambda: review.stage("candidate", self.tag, "8", self.commit, self.archive, review.REPO))
        link = self.root / "outside"
        link.mkdir()
        self.dest.rename(self.root / "actual")
        self.dest.symlink_to(link, target_is_directory=True)
        self.blocked()

    def testArchiveTamperAndLinkAreRejected(self):
        copy = self.root / "copy.zip"
        self.archive.rename(copy)
        self.archive.symlink_to(copy)
        self.blocked()
        self.archive.unlink()
        content = copy.read_bytes()
        self.archive.write_bytes(content[:-1] + bytes([content[-1] ^ 1]))
        self.blocked()
        self.answer.assert_not_called()

    def testMetadataDirtyTreeAndSignatureRechecked(self):
        self.dirty = True
        self.blocked()
        self.dirty = False
        self.valid = False
        self.blocked()
        self.valid = True
        meta = self.dest / "review.json"
        info = review.read(meta)
        info["team"] = "other"
        meta.write_text(json.dumps(info))
        self.blocked()
        self.answer.assert_not_called()

    def testSwapDuringConfirmationIsRejected(self):
        def replace(prompt):
            self.archive.write_bytes(b"substituted")
            return self.answer.return_value
        self.answer.side_effect = replace
        self.blocked()

    def testOneSubmissionDoesNotStapleOrRepeat(self):
        self.invoke()
        self.assertTrue((self.dest / "accepted.json").exists())
        self.assertNotIn("mock-profile", self.output.getvalue())
        with self.assertRaises(review.Rejected):
            self.invoke()
        self.request.assert_called_once()
        self.answer.assert_called_once()

    def testRejectionDoesNotFinalize(self):
        self.result["status"] = "Invalid"
        with self.assertRaises(review.Rejected):
            self.invoke()
        self.assertFalse((self.dest / "accepted.json").exists())
        self.assertTrue((self.dest / "not-accepted.json").exists())
        with self.assertRaises(review.Rejected):
            self.invoke("finalize")
        self.request.assert_called_once()

    def testFailedExitCannotBecomeAccepted(self):
        self.rc = 1
        with self.assertRaises(review.Rejected):
            self.invoke()
        self.assertFalse((self.dest / "accepted.json").exists())

    def testUncertainResponseLocksOutRetry(self):
        self.request.side_effect = subprocess.CalledProcessError(1, "mock")
        with self.assertRaises(subprocess.CalledProcessError):
            self.invoke()
        with self.assertRaises(review.Rejected):
            self.invoke()
        self.request.assert_called_once()
        self.assertFalse((self.dest / "accepted.json").exists())

    def testResponseWithoutIDNeverCompletesSubmission(self):
        self.result = {"status": "Accepted"}
        with self.assertRaises(review.Rejected):
            self.invoke()
        self.assertTrue((self.dest / "submit-attempt.json").exists())
        self.assertFalse((self.dest / "accepted.json").exists())
        with self.assertRaises(review.Rejected):
            self.invoke()
        self.request.assert_called_once()

    def testFinalizationRequiresMatchingReceipt(self):
        self.blocked(lambda: self.invoke("finalize"))
        review.save(self.dest / "submit-attempt.json", {"tag": self.tag, "sha256": self.digest})
        review.save(self.dest / "accepted.json", dict(self.result, sha256="0" * 64, tag=self.tag))
        self.blocked(lambda: self.invoke("finalize"))
        self.answer.assert_not_called()

    def testFinalizeRequiresSeparateConfirmationAndUsesOriginalPayload(self):
        self.verifyFinalization("acent-labs/git-desk", "Git-Desk")

    def testNewRepositoryUsesNewReleasePaths(self):
        self.prepare("candidate", "acent-labs/acent-project")
        self.verifyFinalization("acent-labs/acent-project", "ACENT-Project")

    def verifyFinalization(self, repository, prefix):
        self.invoke()
        os.environ["ACENT_PROJECT_SPARKLE_ARCHIVE"] = "fixture"
        actions = []

        def tools(*args, **options):
            if args[0] == "/usr/bin/xcrun":
                actions.append(args[2])
                if args[2] == "staple":
                    self.assertTrue((args[3] / "Contents/Info.plist").exists())
            elif args[0] == "/usr/bin/ditto" and args[1] == "-c":
                args[-1].write_bytes(b"stapled")
            elif args[0] == "/usr/bin/ditto" and args[1] == "-x" and args[-1].name == "contents":
                return self.offline(*args, **options)
            elif Path(args[0]).name == "generate_appcast":
                self.assertEqual(args[-2], f"https://github.com/{repository}/releases/download/{self.tag}/")
                (args[-1] / "appcast.xml").write_bytes(b"signed-feed")
            elif args[1] == "verify":
                self.assertEqual(args[2], repository)
            elif args[0] == "git":
                return self.offline(*args, **options)
            return b""

        with patch.object(review, "run", side_effect=tools):
            with self.assertRaises(review.Rejected):
                self.invoke("finalize")
            self.assertEqual(actions, [])
            self.answer.return_value = f"FINALIZE {self.tag} {self.digest}"
            self.invoke("finalize")
            self.assertEqual(actions, ["staple", "validate", "validate"])
            output = self.root / "build" / "updates" / self.tag
            self.assertEqual((output / f"{prefix}-0.5.9-macOS.zip").read_bytes(), b"stapled")
            if repository == review.REPO:
                self.assertEqual((output / "manual" / "ACENT-Project-0.5.9-macOS.zip").read_bytes(), b"stapled")
            else:
                self.assertFalse((output / "manual").exists())
            self.assertEqual((output / "appcast.xml").read_bytes(), b"signed-feed")
            self.assertEqual(review.sha(self.archive), self.digest)
            with self.assertRaises(review.Rejected):
                self.invoke("finalize")
            self.request.assert_called_once()


if __name__ == "__main__":
    unittest.main()
