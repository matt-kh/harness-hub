"""harness release check | notes against a throw-away fixture repository."""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import tempfile
import unittest

from helpers import REPO  # noqa: E402,F401  (puts lib/ on sys.path)

from harness import pack as P
from harness import release as R
from harness.util import HarnessError

GIT_ENV = {
    "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1", "GIT_TERMINAL_PROMPT": "0", "GIT_CONFIG_COUNT": "0",
    "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@example.com",
    "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@example.com",
}

CHANGELOG = """# Changelog

## [Unreleased]

## [{v}] - 2026-09-30

### Added

- the first thing

[Unreleased]: https://example.com/compare/{v}...HEAD
[{v}]: https://example.com/releases/tag/{v}
"""


class ReleaseCheckTest(unittest.TestCase):
    def setUp(self):
        self._env = {k: os.environ.get(k) for k in list(GIT_ENV) + ["GITHUB_REPOSITORY"]}
        os.environ.update(GIT_ENV)
        os.environ["GITHUB_REPOSITORY"] = "owner/repo"
        self.tmp = tempfile.mkdtemp(prefix="harness-release-")
        self.repo = os.path.join(self.tmp, "hub")
        os.makedirs(self.repo)
        self.git("init", "-q", "-b", "main")
        self.release("1.2.3")
        self.git("update-ref", "refs/remotes/origin/main", "HEAD")

    def tearDown(self):
        for k, v in self._env.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v
        shutil.rmtree(self.tmp, ignore_errors=True)

    def git(self, *args):
        return subprocess.run(["git"] + list(args), cwd=self.repo, check=True,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout.decode()

    def write(self, rel, text):
        path = os.path.join(self.repo, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(text)

    def release(self, version, changelog=None, tag=True, annotated=True):
        self.write("VERSION", version + "\n")
        self.write("CHANGELOG.md", changelog if changelog is not None else CHANGELOG.format(v=version))
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "release %s" % version)
        if tag:
            if annotated:
                self.git("tag", "-a", version, "-m", "harness-hub " + version)
            else:
                self.git("tag", version)

    def check(self, tag, **kw):
        kw.setdefault("remote", "origin")
        return R.check(self.repo, tag, **kw)

    def assertProblem(self, res, needle):
        self.assertFalse(res["ok"], res)
        self.assertTrue(any(needle in p for p in res["problems"]), res["problems"])

    def test_ok(self):
        res = self.check("1.2.3")
        self.assertTrue(res["ok"], res)
        self.assertEqual((res["version"], res["prerelease"]), ("1.2.3", False))
        self.assertEqual(res["commit"], self.git("rev-parse", "HEAD").strip())
        self.assertEqual(res["signature"], "unsigned")
        # no origin remote is configured: the fetch only warns, the local ref decides
        self.assertTrue(any("git fetch origin main failed" in w for w in res["warnings"]), res["warnings"])
        json.dumps(res)
        self.assertTrue(R.check(self.repo, None, fetch=False)["ok"])  # the tag on HEAD

    def test_unsigned_tag_is_a_warning(self):
        res = self.check("1.2.3")
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["signature"], "unsigned")
        self.assertTrue(any("is not signed" in w and "git tag -s 1.2.3" in w for w in res["warnings"]), res["warnings"])

    def ssh_key(self, name):
        """A fresh ed25519 key pair; returns (private key path, public key text)."""
        if not shutil.which("ssh-keygen"):
            self.skipTest("ssh-keygen not on PATH")
        key = os.path.join(self.tmp, name)
        subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", name, "-f", key],
                       check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        with open(key + ".pub", encoding="utf-8") as fh:
            return key, fh.read().strip()

    def ssh_signed_release(self, version, signer_key, allowed_pub):
        """Commit VERSION/CHANGELOG (+ allowed signers when given) and tag it signed by signer_key."""
        if allowed_pub is not None:
            self.write(".github/allowed_signers", "t@example.com %s\n" % " ".join(allowed_pub.split()[:2]))
        self.release(version, tag=False)
        self.git("-c", "gpg.format=ssh", "-c", "user.signingkey=%s" % signer_key,
                 "tag", "-s", version, "-m", "harness-hub " + version)
        self.git("update-ref", "refs/remotes/origin/main", "HEAD")

    def test_ssh_signed_tag_verifies_against_allowed_signers(self):
        key, pub = self.ssh_key("release")
        self.ssh_signed_release("1.3.0", key, pub)
        res = self.check("1.3.0")
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["signature"], "ok", res)
        self.assertTrue(any(i.startswith("signed tag: ssh signature") for i in res["info"]), res["info"])

    def test_ssh_signed_tag_by_an_unlisted_key_is_a_problem(self):
        key, _pub = self.ssh_key("intruder")
        _other, listed = self.ssh_key("release")
        self.ssh_signed_release("1.3.0", key, listed)
        res = self.check("1.3.0")
        self.assertEqual(res["signature"], "bad", res)
        self.assertProblem(res, "does not verify")

    def test_signed_tag_without_a_key_file_is_a_warning(self):
        key, _pub = self.ssh_key("release")
        self.ssh_signed_release("1.3.0", key, None)
        res = self.check("1.3.0")
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["signature"], "unverifiable")
        self.assertTrue(any(".github/allowed_signers does not exist" in w for w in res["warnings"]), res["warnings"])

    def gpg_key(self, name):
        """A fresh OpenPGP key in its own GNUPGHOME; returns (env for signing, armoured public key)."""
        if not shutil.which("gpg"):
            self.skipTest("gpg not on PATH")
        # a short home: gpg-agent's socket path must fit sun_path (104 bytes on macOS, whose
        # $TMPDIR alone is ~50)
        home = tempfile.mkdtemp(prefix="g", dir="/tmp" if os.path.isdir("/tmp") else None)
        self.addCleanup(shutil.rmtree, home, True)
        env = dict(os.environ, GNUPGHOME=home, TEST_SIGNER="%s@example.com" % name)
        if shutil.which("gpgconf"):  # stop the agent the key generation starts
            self.addCleanup(subprocess.run, ["gpgconf", "--kill", "all"], env=env,
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        uid = "%s <%s@example.com>" % (name, name)
        gpg = ["gpg", "--batch", "--quiet", "--pinentry-mode", "loopback", "--passphrase", ""]
        gen = subprocess.run(gpg + ["--quick-gen-key", uid, "ed25519", "sign", "never"],
                             env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if gen.returncode != 0:
            self.skipTest("gpg cannot generate a key here: %s" % gen.stderr.decode(errors="replace").strip()[:200])
        pub = subprocess.run(["gpg", "--batch", "--armor", "--export", "%s@example.com" % name], env=env,
                             check=True, stdout=subprocess.PIPE).stdout.decode()
        return env, pub

    def gpg_signed_release(self, version, signer_env, keys):
        self.write(".github/release-keys.asc", keys)
        self.release(version, tag=False)
        signer = signer_env["TEST_SIGNER"]
        subprocess.run(["git", "tag", "-u", signer, "-m", "harness-hub " + version, version], cwd=self.repo,
                       env=signer_env, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.git("update-ref", "refs/remotes/origin/main", "HEAD")

    def test_openpgp_signed_tag_verifies_against_release_keys(self):
        env, pub = self.gpg_key("release")
        self.gpg_signed_release("1.3.0", env, pub)
        res = self.check("1.3.0")  # verified with a throw-away keyring, not the signer's GNUPGHOME
        self.assertEqual(res["signature"], "ok", res)
        self.assertTrue(res["ok"], res)

    def test_openpgp_signed_tag_by_an_unlisted_key_is_a_problem(self):
        env, _pub = self.gpg_key("intruder")
        _other, listed = self.gpg_key("release")
        self.gpg_signed_release("1.3.0", env, listed)
        res = self.check("1.3.0")
        self.assertEqual(res["signature"], "bad", res)
        self.assertProblem(res, "does not verify")

    def test_developer_trust_policy_does_not_fail_a_good_signature(self):
        env, pub = self.gpg_key("release")
        self.gpg_signed_release("1.3.0", env, pub)
        policy = {"GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "gpg.minTrustLevel", "GIT_CONFIG_VALUE_0": "fully"}
        old = {k: os.environ.get(k) for k in policy}
        os.environ.update(policy)
        try:
            res = self.check("1.3.0")
        finally:
            for k, v in old.items():
                if v is None:
                    os.environ.pop(k, None)
                else:
                    os.environ[k] = v
        self.assertEqual(res["signature"], "ok", res)

    def test_signature_marker_in_the_message_is_not_a_signature(self):
        self.release("1.3.0", tag=False)
        self.git("tag", "-a", "1.3.0", "-m", "quote:\n-----BEGIN PGP SIGNATURE-----\nnot one\n\nmore text")
        self.git("update-ref", "refs/remotes/origin/main", "HEAD")
        res = self.check("1.3.0")
        self.assertEqual(res["signature"], "unsigned", res)
        self.assertTrue(res["ok"], res)

    def test_lightweight_tag(self):
        self.git("tag", "-d", "1.2.3")
        self.git("tag", "1.2.3")
        self.assertProblem(self.check("1.2.3"), "lightweight")

    def test_missing_tag(self):
        self.assertProblem(self.check("9.9.9"), "does not exist")

    def test_version_mismatch(self):
        self.release("1.2.4", changelog=CHANGELOG.format(v="1.2.5"), tag=False)
        self.git("tag", "-a", "1.2.5", "-m", "r")
        self.git("update-ref", "refs/remotes/origin/main", "HEAD")
        self.assertProblem(self.check("1.2.5"), "VERSION at 1.2.5 is '1.2.4'")

    def test_missing_section(self):
        self.release("1.2.4", changelog="# Changelog\n\n## [Unreleased]\n\n## [1.2.3] - 2026-09-30\n- a\n")
        self.git("update-ref", "refs/remotes/origin/main", "HEAD")
        res = self.check("1.2.4")
        self.assertProblem(res, "no '## [1.2.4] - YYYY-MM-DD' heading")
        self.assertTrue(any("link line" in w for w in res["warnings"]))

    def test_bad_date(self):
        self.release("1.2.4", changelog=CHANGELOG.format(v="1.2.4").replace("2026-09-30", "2026-13-40"))
        self.git("update-ref", "refs/remotes/origin/main", "HEAD")
        self.assertProblem(self.check("1.2.4"), "YYYY-MM-DD")

    def test_leftover_unreleased(self):
        text = CHANGELOG.format(v="1.2.4").replace("## [Unreleased]\n", "## [Unreleased]\n\n### Fixed\n\n- stray\n")
        self.release("1.2.4", changelog=text)
        self.git("update-ref", "refs/remotes/origin/main", "HEAD")
        self.assertProblem(self.check("1.2.4"), "[Unreleased] still holds")

    def test_non_semver_and_build_tags(self):
        for bad in ("1.2", "v1.2", "vnext", "01.2.3"):
            self.assertProblem(self.check(bad), "not SemVer 2.0.0")
        self.git("tag", "-a", "1.2.3+build.7", "-m", "r")
        self.assertProblem(self.check("1.2.3+build.7"), "+build")

    def test_v_prefixed_tag_is_rejected(self):
        # the tag exists and points at a valid release commit: only its name is wrong
        self.git("tag", "-a", "v1.2.3", "-m", "r")
        res = self.check("v1.2.3")
        self.assertProblem(res, "tag names are bare SemVer: 1.2.3, not v1.2.3")
        self.assertIsNone(res["version"])
        self.assertProblem(self.check("v1.2"), "tag names are bare SemVer: X.Y.Z, not vX.Y.Z")

    def test_not_on_main(self):
        self.git("checkout", "-q", "-b", "side")
        self.release("1.2.4")
        res = self.check("1.2.4")
        self.assertProblem(res, "is not on origin/main")
        self.assertTrue(self.check("1.2.4", fetch=False)["ok"])  # --no-remote rehearsal

    def test_dirty_tree_and_head_elsewhere(self):
        self.write("new.txt", "x\n")
        self.assertProblem(self.check("1.2.3"), "dirty")
        os.unlink(os.path.join(self.repo, "new.txt"))
        self.git("commit", "-q", "--allow-empty", "-m", "after")
        self.git("update-ref", "refs/remotes/origin/main", "HEAD")
        res = self.check("1.2.3")
        self.assertTrue(res["ok"], res)
        self.assertTrue(any("not the tag commit" in w for w in res["warnings"]))

    def test_tracked_local(self):
        self.write("local/harness.toml", "x = 1\n")
        self.git("add", "-f", "local/harness.toml")
        self.git("commit", "-q", "-m", "oops")
        self.git("rm", "-q", "--cached", "local/harness.toml")
        os.unlink(os.path.join(self.repo, "local/harness.toml"))
        self.release("1.2.4")
        self.git("update-ref", "refs/remotes/origin/main", "HEAD")
        self.assertProblem(self.check("1.2.4"), "local/")

    def test_tool_asset_clash(self):
        lock = {"tool": "a", "version": "1", "verified": True,
                "assets": {"linux/amd64": {"url": "https://example.com/x/same.tar.gz", "sha256": "0" * 64}}}
        self.write("tools/a.lock.json", json.dumps(lock))
        lock["tool"] = "b"
        self.write("tools/b.lock.json", json.dumps(lock))
        self.release("1.2.4")
        self.git("update-ref", "refs/remotes/origin/main", "HEAD")
        self.assertProblem(self.check("1.2.4"), "unique basenames")

    def test_prerelease(self):
        self.release("1.3.0-rc.1")
        self.git("update-ref", "refs/remotes/origin/main", "HEAD")
        res = self.check("1.3.0-rc.1")
        self.assertTrue(res["ok"], res)
        self.assertTrue(res["prerelease"])

    # ------------------------------------------------------------------ notes
    def test_notes(self):
        rel = os.path.join(self.tmp, "rel")
        P.pack(self.repo, rel, tag="1.2.3", self_extract=True, log=lambda *a: None)
        text = R.notes(self.repo, "1.2.3", rel_dir=rel)
        self.assertTrue(text.startswith("# harness-hub 1.2.3\n"))
        self.assertIn("### Added\n\n- the first thing", text)
        self.assertNotIn("[1.2.3]: https://", text)
        self.assertIn("sh harness-hub-1.2.3.run --check", text)
        self.assertIn("git clone -b 1.2.3 harness-hub-1.2.3.bundle ~/harness-hub", text)
        self.assertIn("gh attestation verify harness-hub-1.2.3.bundle -R owner/repo", text)
        self.assertIn("cosign verify-blob harness-hub-1.2.3.bundle --bundle harness-hub-1.2.3.bundle.sigstore.json", text)
        self.assertIn("--certificate-identity https://github.com/owner/repo/.github/workflows/release.yml"
                      "@refs/tags/1.2.3", text)
        self.assertIn("--predicate-type https://spdx.dev/Document/v2.3", text)
        self.assertIn("harness-hub-1.2.3.spdx.json", text)
        self.assertIn("## SHA256SUMS\n\n```\n", text)
        with open(os.path.join(rel, "SHA256SUMS"), encoding="utf-8") as fh:
            self.assertIn(fh.read().rstrip("\n"), text)
        self.assertNotIn("Pre-release", text)

    def test_notes_prerelease_and_missing_section(self):
        self.release("1.3.0-rc.1")
        text = R.notes(self.repo, "1.3.0-rc.1")
        self.assertIn("Pre-release", text)
        self.assertIn("--to 1.3.0-rc.1", text)
        with self.assertRaises(HarnessError):
            R.notes(self.repo, "9.9.9")

    def _long_changelog(self, v, summary):
        bullets = "".join("- change number %d %s\n" % (i, "x" * 80) for i in range(R.NOTES_LIMIT // 90 + 50))
        lead = (summary + "\n\n") if summary else ""
        return ("# Changelog\n\n## [Unreleased]\n\n## [%s] - 2026-12-02\n\n%s### Changed\n\n%s\n"
                "[%s]: https://example.com/releases/tag/%s\n" % (v, lead, bullets, v, v))

    def test_long_section_notes_carry_summary_and_link(self):
        self.release("1.4.0", changelog=self._long_changelog("1.4.0", "Upgrade summary: run harness apply."))
        res = self.check("1.4.0", fetch=False)
        self.assertTrue(res["ok"], res)
        self.assertTrue(any("release-notes limit; the release notes carry its summary" in w
                            for w in res["warnings"]), res["warnings"])
        text = R.notes(self.repo, "1.4.0")
        self.assertLess(len(text), R.NOTES_LIMIT)
        self.assertIn("Upgrade summary: run harness apply.", text)
        self.assertNotIn("### Changed", text)
        self.assertIn("https://github.com/owner/repo/blob/1.4.0/CHANGELOG.md", text)
        self.assertIn("## Verify", text)

    def test_long_section_without_summary(self):
        self.release("1.5.0", changelog=self._long_changelog("1.5.0", ""))
        res = self.check("1.5.0", fetch=False)
        self.assertTrue(any("has no summary" in w for w in res["warnings"]), res["warnings"])
        text = R.notes(self.repo, "1.5.0")
        self.assertLess(len(text), R.NOTES_LIMIT)
        self.assertIn("read it in [CHANGELOG.md at 1.5.0]", text)

    def test_long_summary_is_an_error(self):
        self.release("1.6.0", changelog=self._long_changelog("1.6.0", "y" * (R.NOTES_LIMIT + 1)))
        self.assertProblem(self.check("1.6.0", fetch=False), "summary (the text before the first ### heading)")
        with self.assertRaises(HarnessError) as cm:
            R.notes(self.repo, "1.6.0")
        self.assertIn("is %d characters" % (R.NOTES_LIMIT + 1), str(cm.exception))

    def test_notes_body_boundary(self):
        exact = "- a\n" + "x" * (R.NOTES_LIMIT - 4)
        self.assertEqual(len(exact), R.NOTES_LIMIT)
        self.assertEqual(R.notes_body(exact, "1.0.0", "1.0.0", "o/r"), exact)
        over = "Summary.\n\n### Added\n\n" + "x" * R.NOTES_LIMIT
        got = R.notes_body(over, "1.0.0", "1.0.0", "o/r")
        self.assertTrue(got.startswith("Summary.\n\nThe full list of changes in 1.0.0"), got[:80])
        self.assertIn("https://github.com/o/r/blob/1.0.0/CHANGELOG.md", got)


if __name__ == "__main__":
    unittest.main()
