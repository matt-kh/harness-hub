"""``harness release check | notes``: the preflight and the notes of a tag-driven release.

``check [TAG]`` (default: the tag on HEAD) reports a problem (exit 1) when

1. TAG is not bare SemVer 2.0.0 (``X.Y.Z`` or ``X.Y.Z-pre.N``; a ``v`` prefix is rejected), or carries
   ``+build`` metadata (tag names stay comparable across forges)
2. TAG does not exist or is lightweight (releases need an annotated tag), or TAG is signed and
   its signature does not verify against the keys committed at TAG: ``.github/allowed_signers``
   (SSH, git's allowed-signers format) or ``.github/release-keys.asc`` (OpenPGP). An unsigned
   tag, or a signed one with no key file to check it against, is a warning: signing is
   recommended, not required (see CONTRIBUTING "Releases")
3. ``VERSION`` at TAG (and in the working tree when HEAD is the tag commit) is not TAG
4. ``CHANGELOG.md`` at TAG has no ``## [X.Y.Z] - YYYY-MM-DD`` heading with a valid date, or
   its ``[Unreleased]`` section still holds entries (warning: the ``[X.Y.Z]: …`` link line
   is missing)
5. ``local/`` is tracked at TAG or anywhere in its history
6. the working tree is dirty (warning: HEAD is not the tag commit)
7. unless ``--no-remote``: TAG's commit is not on ``REMOTE/BRANCH`` after ``git fetch``
8. two ``tools/*.lock.json`` assets of the release platforms share a basename (GitHub
   release assets are flat)

A CHANGELOG section too long for a GitHub release body (``NOTES_LIMIT``) is a warning: the
notes then carry only the section's summary (the text before its first ``###`` heading) and a
link to ``CHANGELOG.md`` at TAG; a summary too long for that is a problem.

``--json`` adds ``prerelease`` for the workflow. ``notes TAG [--dir DIR] [--out FILE]`` prints
the release notes: the CHANGELOG section of TAG, install lines for the ``.run`` and the bundle,
the verification commands and, with ``--dir``, the release directory's ``SHA256SUMS``.
"""
from __future__ import annotations

import datetime
import json
import os
import re
import shutil
import tempfile
from typing import Any, Dict, List, Optional, Tuple

from . import pack as P
from .upgrade import changelog_section
from .util import SEMVER_RE, HarnessError, atomic_write, hub_home, is_prerelease, parse_semver, run_argv, tilde

RELEASE_PLATFORMS = ("linux/amd64", "linux/arm64", "darwin/amd64", "darwin/arm64")
# GitHub rejects a release body over 125,000 characters. The CHANGELOG part stays under
# NOTES_LIMIT, which leaves headroom for the install, verify and SHA256SUMS blocks.
GITHUB_BODY_LIMIT = 125000
NOTES_LIMIT = 120000
_UNRELEASED_RE = re.compile(r"(?ms)^## \[Unreleased\][^\n]*\n(.*?)(?=^## |\Z)")


def _git(root: str, args: List[str]):
    return P._git(args, cwd=root, timeout=120)


# Keys that may sign release tags, read from the tagged tree (the commit is on main, so a change
# to them went through a reviewed pull request like any other).
ALLOWED_SIGNERS = ".github/allowed_signers"   # SSH keys: "<principal> <key-type> <base64-key>"
RELEASE_KEYS = ".github/release-keys.asc"     # OpenPGP public keys, ASCII-armoured


# Keyless signatures (cosign sign-blob in release.yml) carry the workflow's GitHub OIDC identity.
OIDC_ISSUER = "https://token.actions.githubusercontent.com"
SPDX_PREDICATE = "https://spdx.dev/Document/v2.3"


def signer_identity(slug: str, tag: str) -> str:
    """The certificate identity of the release workflow run that signed TAG's assets."""
    return "https://github.com/%s/.github/workflows/release.yml@refs/tags/%s" % (slug, tag)


def sbom_name(tag: str) -> str:
    return "harness-hub-%s.spdx.json" % tag


def _signature_block(raw: str) -> str:
    """The trailing signature block of a tag object (git appends it after the message), or ''."""
    i = raw.rfind("\n-----BEGIN ")
    if i < 0:
        return ""
    block = raw[i + 1:]
    return block if block.rstrip().endswith("-----") else ""


def verify_tag_signature(root: str, tag: str) -> Tuple[str, str]:
    """Return ``(status, detail)`` for TAG's signature: ``unsigned``, ``ok``, ``bad`` or
    ``unverifiable`` (signed, but no key file at TAG, no tool, a timeout or an unsupported format).

    The keys are read from TAG's own tree, which is trustworthy only because check 7 requires
    TAG's commit to be on REMOTE/BRANCH (a reviewed main). The two checks depend on each other.
    The verifier ignores the developer's own signing config (programs, trust level, keyring)."""
    ref = "refs/tags/%s" % tag
    _rc, raw, _e = _git(root, ["cat-file", "tag", ref])
    block = _signature_block(raw)
    if block.startswith("-----BEGIN SSH SIGNATURE-----"):
        fmt, keyfile, tool = "ssh", ALLOWED_SIGNERS, "ssh-keygen"
    elif block.startswith("-----BEGIN PGP SIGNATURE-----"):
        fmt, keyfile, tool = "openpgp", RELEASE_KEYS, "gpg"
    elif block.startswith("-----BEGIN SIGNED MESSAGE-----"):
        return "unverifiable", "X.509 (gpgsm) signatures are not checked; sign with an SSH or OpenPGP key"
    else:
        return "unsigned", ""
    keys = _show(root, "%s:%s" % (ref, keyfile))
    if not keys or not keys.strip():
        return "unverifiable", ("%s-signed, but %s does not exist at %s; commit the signer's public key "
                                "there (CONTRIBUTING \"Releases\")" % (fmt, keyfile, tag))
    program = shutil.which(tool)
    if not program:
        return "unverifiable", "%s-signed, but %s is not on PATH to check it" % (fmt, tool)
    env = dict(os.environ, GIT_TERMINAL_PROMPT="0", LC_ALL="C")
    tmp = tempfile.mkdtemp(prefix="harness-tagsig-")
    gnupg_home = None
    try:
        # pin what git runs: the tool found above, no trust-level policy of the developer's
        args = ["git", "-c", "gpg.minTrustLevel=undefined"]
        path = os.path.join(tmp, "keys")
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(keys)
        if fmt == "ssh":
            args += ["-c", "gpg.ssh.program=%s" % program, "-c", "gpg.ssh.allowedSignersFile=%s" % path]
        else:
            # a throw-away keyring holding only the committed release keys, never the developer's
            gnupg_home = os.path.join(tmp, "gnupg")
            os.mkdir(gnupg_home, 0o700)
            env["GNUPGHOME"] = gnupg_home
            args += ["-c", "gpg.openpgp.program=%s" % program, "-c", "gpg.program=%s" % program]
            rc, out, err = run_argv([program, "--batch", "--quiet", "--import", path], timeout=60, env=env)
            if rc != 0:
                return "unverifiable", "gpg could not import %s at %s: %s" % (
                    keyfile, tag, ((err or out).strip().splitlines() or ["rc=%d" % rc])[-1])
        rc, out, err = run_argv(args + ["verify-tag", "--verbose", ref], cwd=root, timeout=60, env=env)
    finally:
        if gnupg_home and shutil.which("gpgconf"):  # stop the temp keyring's agent, never the developer's
            run_argv(["gpgconf", "--kill", "all"], timeout=10, env=env)
        shutil.rmtree(tmp, ignore_errors=True)
    lines = (err or out).strip().splitlines()
    why = next((ln for ln in lines if re.search(r"Good|BAD|Can't check|No principal|ERROR|error", ln)),
               (lines or ["(no output)"])[-1])
    detail = "%s signature, checked against %s: %s" % (fmt, keyfile, why.strip())
    if rc in (124, 127):  # timeout, or the program vanished: not evidence of a bad signature
        return "unverifiable", detail
    return ("ok" if rc == 0 else "bad"), detail


def _show(root: str, rev_path: str) -> Optional[str]:
    rc, out, _e = _git(root, ["show", rev_path])
    return out if rc == 0 else None


def _rev(root: str, rev: str) -> Optional[str]:
    rc, out, _e = _git(root, ["rev-parse", "--verify", "-q", rev])
    return out.strip() if rc == 0 and out.strip() else None


def head_tag(root: str) -> Optional[str]:
    rc, out, _e = _git(root, ["describe", "--tags", "--exact-match", "HEAD"])
    return out.strip() if rc == 0 and out.strip() else None


def tool_asset_clashes(root: str, platforms=RELEASE_PLATFORMS) -> List[str]:
    from . import tools as T

    seen: Dict[str, str] = {}
    clashes: List[str] = []
    tdir = os.path.join(root, "tools")
    locks = sorted(f[:-len(".lock.json")] for f in os.listdir(tdir) if f.endswith(".lock.json")) \
        if os.path.isdir(tdir) else []
    for tool in locks:
        assets = (T.load_lock(root, tool) or {}).get("assets") or {}
        for key in platforms:
            a = assets.get(key)
            if not a:
                continue
            base = os.path.basename(a["url"].split("?", 1)[0])
            where = "%s %s" % (tool, key)
            if base in seen:
                clashes.append("%s and %s both ship tools/%s" % (seen[base], where, base))
            else:
                seen[base] = where
    return clashes


def check(home: str, tag: Optional[str] = None, remote: str = "origin", branch: str = "main",
          fetch: bool = True) -> Dict[str, Any]:
    root = P.repo_root(home)
    res: Dict[str, Any] = {"tag": tag, "version": None, "commit": None, "prerelease": False,
                           "problems": [], "warnings": [], "info": [], "ok": False}
    problems, warnings, info = res["problems"], res["warnings"], res["info"]

    def done() -> Dict[str, Any]:
        res["ok"] = not problems
        return res

    if not tag:
        tag = head_tag(root)
        res["tag"] = tag
        if not tag:
            problems.append("HEAD carries no tag; pass TAG, or tag the release commit first: "
                            "git tag -a X.Y.Z -m \"harness-hub X.Y.Z\"")
            return done()
    # 1. bare SemVer 2.0.0 (no v prefix), no +build
    v = parse_semver(tag)
    if v is None or not SEMVER_RE.match(tag):
        hint = ""
        if tag[:1] in ("v", "V"):
            bare = tag[1:] if SEMVER_RE.match(tag[1:]) else "X.Y.Z"
            hint = "tag names are bare SemVer: %s, not %s; " % (bare, tag if bare != "X.Y.Z" else "vX.Y.Z")
        problems.append("tag %s is not SemVer 2.0.0; %suse X.Y.Z or X.Y.Z-rc.N, no v prefix "
                        "(git tag -d %s, then git tag -a X.Y.Z -m ...)" % (tag, hint, tag))
        return done()
    if v[4]:
        problems.append("tag %s carries +build metadata; release tags are X.Y.Z[-pre] only "
                        "(re-tag without the +%s part)" % (tag, v[4]))
    version = tag.split("+", 1)[0]
    res["version"] = version
    res["prerelease"] = is_prerelease(tag)
    # 2. annotated; a signature, when present, must verify
    _rc, out, _e = _git(root, ["for-each-ref", "--format=%(objecttype)", "refs/tags/%s" % tag])
    kind = out.strip()
    if not kind:
        problems.append("tag %s does not exist; create it on the release commit: git tag -a %s -m \"harness-hub %s\""
                        % (tag, tag, tag))
        return done()
    if kind != "tag":
        problems.append("tag %s is lightweight; releases need an annotated tag: git tag -d %s && git tag -a %s -m "
                        "\"harness-hub %s\"" % (tag, tag, tag, tag))
    else:
        status, detail = verify_tag_signature(root, tag)
        res["signature"] = status
        if status == "ok":
            info.append("signed tag: %s" % detail)
        elif status == "bad":
            problems.append("tag %s has a signature that does not verify (%s); re-sign it with a key listed "
                            "in %s or %s: git tag -d %s && git tag -s %s -m \"harness-hub %s\""
                            % (tag, detail, ALLOWED_SIGNERS, RELEASE_KEYS, tag, tag, tag))
        elif status == "unverifiable":
            warnings.append("tag %s is signed but not verified: %s" % (tag, detail))
        else:
            warnings.append("annotated tag %s is not signed; signing is recommended: git tag -d %s && "
                            "git tag -s %s -m \"harness-hub %s\" (key setup: CONTRIBUTING \"Releases\")"
                            % (tag, tag, tag, tag))
    commit = _rev(root, "refs/tags/%s^{commit}" % tag)
    res["commit"] = commit
    head = _rev(root, "HEAD")
    # 3. VERSION
    at_tag = (_show(root, "%s:VERSION" % tag) or "").strip()
    if at_tag != version:
        problems.append("VERSION at %s is %r, want %r; bump VERSION in the release PR, merge, then re-tag"
                        % (tag, at_tag or "(missing)", version))
    if head == commit:
        try:
            with open(os.path.join(root, "VERSION"), encoding="utf-8") as fh:
                wt = fh.read().strip()
        except OSError:
            wt = ""
        if wt != version:
            problems.append("working-tree VERSION is %r, want %r; restore it (git checkout -- VERSION)" % (wt, version))
    # 4. CHANGELOG
    log = _show(root, "%s:CHANGELOG.md" % tag) or ""
    m = re.search(r"(?m)^## \[%s\] - (\S+)\s*$" % re.escape(version), log)
    if not m:
        problems.append("CHANGELOG.md at %s has no '## [%s] - YYYY-MM-DD' heading; rename [Unreleased] to it in the "
                        "release PR" % (tag, version))
    else:
        try:
            datetime.datetime.strptime(m.group(1), "%Y-%m-%d")
        except ValueError:
            problems.append("CHANGELOG.md heading for %s has date %r; write YYYY-MM-DD" % (version, m.group(1)))
    body = changelog_section(log, version) if m else None
    if body is not None and len(body) > NOTES_LIMIT:
        try:
            notes_body(body, version, tag, _repo_slug(root))
        except HarnessError as e:
            problems.append(str(e))
        else:
            if _summary(body):
                warnings.append("CHANGELOG.md [%s] is %d characters, over the %d release-notes limit; the "
                                "release notes carry its summary (the text before the first ### heading) and "
                                "link to CHANGELOG.md at %s" % (version, len(body), NOTES_LIMIT, tag))
            else:
                warnings.append("CHANGELOG.md [%s] is %d characters, over the %d release-notes limit, and has "
                                "no summary; the release notes carry only a link to CHANGELOG.md at %s. Add a "
                                "short paragraph under the heading, before the first ### heading, in the "
                                "release PR" % (version, len(body), NOTES_LIMIT, tag))
    um = _UNRELEASED_RE.search(log)
    if um is None:
        warnings.append("CHANGELOG.md at %s has no '## [Unreleased]' section; add an empty one above [%s]"
                        % (tag, version))
    else:
        left = [ln for ln in um.group(1).splitlines() if re.match(r"^(### |\s*[-*] )", ln)]
        if left:
            problems.append("CHANGELOG.md [Unreleased] still holds %d heading/bullet line(s) (first: %r); move them "
                            "into [%s] in the release PR" % (len(left), left[0].strip(), version))
    if log and not re.search(r"(?m)^\[%s\]:\s*\S" % re.escape(version), log):
        warnings.append("CHANGELOG.md has no '[%s]: <compare URL>' link line; add it in the next PR" % version)
    # 5. local/
    leaked = P.local_paths(root, ["refs/tags/%s" % tag])
    if leaked:
        problems.append("local/ is tracked at %s (%s); remove it from history before releasing"
                        % (tag, ", ".join(leaked[:3])))
    # 6. working tree
    dirty = P.dirty_paths(root)
    if dirty:
        problems.append("working tree is dirty (%d path(s), first: %s); commit or stash first"
                        % (len(dirty), dirty[0].strip()))
    if head != commit:
        warnings.append("HEAD (%s) is not the tag commit (%s); the checks read the tag, not the working tree"
                        % ((head or "?")[:7], (commit or "?")[:7]))
    # 7. on REMOTE/BRANCH
    if fetch:
        rc, _o, err = _git(root, ["fetch", "--quiet", remote, branch])
        if rc != 0:
            warnings.append("git fetch %s %s failed (%s); checked the local %s/%s ref"
                            % (remote, branch, (err.strip().splitlines() or ["rc=%d" % rc])[-1], remote, branch))
        ref = "refs/remotes/%s/%s" % (remote, branch)
        if not _rev(root, ref):
            problems.append("%s/%s is unknown; fetch it (git fetch %s %s) or pass --no-remote for a local rehearsal"
                            % (remote, branch, remote, branch))
        else:
            rc, _o, _e = _git(root, ["merge-base", "--is-ancestor", "%s^{commit}" % tag, ref])
            if rc != 0:
                problems.append("%s is not on %s/%s; tag the merge commit on %s (releases come from %s only)"
                                % (tag, remote, branch, branch, branch))
    # 8. flat asset names
    for c in tool_asset_clashes(root):
        problems.append("release assets must have unique basenames: %s; rename one in its tools/*.lock.json" % c)
    return done()


def _summary(body: str) -> str:
    """The text of a CHANGELOG section before its first ``###`` heading."""
    return re.split(r"(?m)^### ", body, maxsplit=1)[0].strip()


def notes_body(body: str, version: str, tag: str, slug: str) -> str:
    """The CHANGELOG part of the release notes: the section itself, or, when it is longer than
    ``NOTES_LIMIT``, its summary plus a link to CHANGELOG.md at TAG. Raises when even that is too long."""
    if len(body) <= NOTES_LIMIT:
        return body
    short = _summary(body)
    url = "https://github.com/%s/blob/%s/CHANGELOG.md" % (slug, tag)
    tail = ("The full list of changes in %s (%d characters) is longer than a GitHub release allows; "
            "read it in [CHANGELOG.md at %s](%s)." % (version, len(body), tag, url))
    out = (short + "\n\n" + tail) if short else tail
    if len(out) > NOTES_LIMIT:
        raise HarnessError("CHANGELOG.md [%s] summary (the text before the first ### heading) is %d characters, "
                           "over the %d release-notes limit; shorten it in the release PR"
                           % (version, len(short), NOTES_LIMIT))
    return out


def _repo_slug(root: str) -> str:
    env = os.environ.get("GITHUB_REPOSITORY", "").strip()
    if env:
        return env
    rc, out, _e = _git(root, ["remote", "get-url", "origin"])
    m = re.search(r"github\.com[:/]([^/\s]+/[^/\s]+?)(?:\.git)?/?$", out.strip()) if rc == 0 else None
    return m.group(1) if m else "OWNER/REPO"


def notes(home: str, tag: str, rel_dir: Optional[str] = None) -> str:
    root = P.repo_root(home)
    version = tag.split("+", 1)[0]
    log = _show(root, "%s:CHANGELOG.md" % tag)
    if log is None:
        raise HarnessError("cannot read CHANGELOG.md at %s; does the tag exist? (git tag -l %s)" % (tag, tag))
    body = changelog_section(log, version)
    if body is None:
        raise HarnessError("CHANGELOG.md at %s has no [%s] section; run harness release check %s" % (tag, version, tag))
    slug = _repo_slug(root)
    body = notes_body(body, version, tag, slug)
    bundle, run = "harness-hub-%s.bundle" % tag, P.run_name(tag)
    have_run = rel_dir is None or os.path.isfile(os.path.join(rel_dir, run))
    lines = ["# harness-hub %s" % tag, ""]
    if is_prerelease(tag):
        lines += ["> Pre-release: `harness upgrade` (default `--to latest`) skips it; "
                  "use `harness upgrade --to %s` to try it." % tag, ""]
    lines += [body, "", "## Install", ""]
    if have_run:
        lines += ["One file (git, bash, python3 >= 3.9 and jq on the target machine):", "", "```sh",
                  "sh %s --check" % run,
                  "sh %s --dest ~/harness-hub --offline --no-install-tools" % run,
                  "```", "",
                  "Run a newer `.run` with the same `--dest` to upgrade that clone.", ""]
    lines += ["From the bundle:", "", "```sh",
              "shasum -a 256 -c SHA256SUMS            # or: sha256sum -c SHA256SUMS",
              "git clone -b %s %s ~/harness-hub" % (tag, bundle),
              "~/harness-hub/bootstrap",
              "```", "",
              "Upgrade an existing hub: `harness upgrade --to %s`." % tag, "",
              "## Verify", "", "```sh",
              "harness verify %s                 # git bundle verify + SHA256SUMS (offline)" % bundle,
              "gh attestation verify %s -R %s    # build provenance (online)" % (bundle, slug),
              "cosign verify-blob %s --bundle %s.sigstore.json \\" % (bundle, bundle),
              "  --certificate-identity %s \\" % signer_identity(slug, tag),
              "  --certificate-oidc-issuer %s   # Sigstore signature (online)" % OIDC_ISSUER,
              "gh attestation verify %s -R %s --predicate-type %s   # SBOM attestation"
              % (bundle, slug, SPDX_PREDICATE),
              "```", "",
              "Every asset has a `<asset>.sigstore.json` signature, and `%s` is the SPDX SBOM. "
              "SECURITY.md \"Verifying a release\" explains each check." % sbom_name(tag)]
    if rel_dir:
        sums = os.path.join(rel_dir, "SHA256SUMS")
        try:
            with open(sums, encoding="utf-8") as fh:
                text = fh.read().rstrip("\n")
        except OSError:
            raise HarnessError("%s: no SHA256SUMS; run harness pack --out %s first" % (tilde(rel_dir), tilde(rel_dir)))
        lines += ["", "## SHA256SUMS", "", "```", text, "```"]
    text = "\n".join(lines) + "\n"
    if len(text.encode("utf-8")) > GITHUB_BODY_LIMIT:
        raise HarnessError("release notes for %s are %d bytes, over GitHub's %d-character release-body limit; "
                           "shorten the CHANGELOG section's summary" % (tag, len(text.encode("utf-8")),
                                                                         GITHUB_BODY_LIMIT))
    return text


def run(ctx: Any, ns: Any) -> int:
    home = hub_home()
    if ns.action == "check":
        res = check(home, ns.tag, remote=ns.remote, branch=ns.branch, fetch=not ns.no_remote)
        if ctx.json:
            print(json.dumps(res, indent=2, sort_keys=True))
        else:
            for i in res["info"]:
                print("info  %s" % i)
            for w in res["warnings"]:
                print("WARN  %s" % w)
            for p in res["problems"]:
                print("FAIL  %s" % p)
            print("release check: %s %s%s" % (res["tag"] or "(no tag)", "ok" if res["ok"] else "FAILED",
                                              " (pre-release)" if res["prerelease"] else ""))
        return 0 if res["ok"] else 1
    if ns.action == "notes":
        text = notes(home, ns.tag, rel_dir=os.path.abspath(ns.dir) if ns.dir else None)
        if ns.out:
            atomic_write(os.path.abspath(ns.out), text.encode("utf-8"), mode=0o644)
            print("wrote %s" % tilde(os.path.abspath(ns.out)))
        else:
            print(text, end="")
        return 0
    raise HarnessError("usage: harness release check [TAG] | notes TAG [--dir DIR] [--out FILE]", 2)
