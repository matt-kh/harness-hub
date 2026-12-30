#!/usr/bin/env bash
# Bump the dev-only lint tools (ruff, mypy, zizmor) to their newest releases that are at least
# LINT_BUMP_COOLDOWN_DAYS old (default 7) and allowed by tools/lint/bounds.txt. This runs the
# three steps of CONTRIBUTING "Python lint and types":
#   1. rewrite the pins in tools/lint/requirements.in;
#   2. recompile tools/lint/requirements.txt with the command in its header (python 3.9 floor,
#      hashes, universal markers);
#   3. set the ruff and mypy additional_dependencies in .pre-commit-config.yaml to the same pins.
# A pin never moves backwards: a tool already newer than the cooldown allows stays where it is,
# and a recompile that would lower any locked package is refused. On any failure the three
# files are restored. Needs uv and python3. Prints one "name old -> new" line per bump on
# stdout. Exits 0 when it bumped something or nothing was due, 1 when a tool needs a new bound
# or the lock would move backwards, 2 on a setup error.
# make bump-lint-tools runs it; .github/workflows/lint-tools-bump.yml runs it every week.
set -eu

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
cd "$ROOT"
IN=tools/lint/requirements.in
LOCK=tools/lint/requirements.txt
BOUNDS=tools/lint/bounds.txt
PC=.pre-commit-config.yaml

command -v uv >/dev/null 2>&1 || {
  echo "bump: uv not found; install uv (https://docs.astral.sh/uv/), or run the lint-tools-bump workflow from the Actions tab" >&2
  exit 2
}
days=${LINT_BUMP_COOLDOWN_DAYS:-7}
case $days in
  '' | *[!0-9]*) echo "bump: LINT_BUMP_COOLDOWN_DAYS must be a whole number of days, e.g. 7" >&2; exit 2 ;;
esac
cutoff=$(python3 -c 'import datetime, sys
d = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(days=int(sys.argv[1]))
print(d.strftime("%Y-%m-%dT%H:%M:%SZ"))' "$days")
export UV_EXCLUDE_NEWER="$cutoff"   # the cooldown, for the tools and their dependencies alike

tmp=$(mktemp -d "${TMPDIR:-/tmp}/lint-bump.XXXXXX")
done_ok=0
cleanup() {
  if [ "$done_ok" != 1 ] && [ -d "$tmp/backup" ]; then
    cat "$tmp/backup/in" >"$IN"; cat "$tmp/backup/lock" >"$LOCK"; cat "$tmp/backup/pc" >"$PC"
    echo "bump: failed; restored $IN, $LOCK and $PC" >&2
  fi
  rm -rf "$tmp"
}
trap cleanup EXIT

# Write $2 into $1 in place (keeps the file's mode; no sed -i, which differs on BSD).
replace_with() { cat "$2" >"$1"; }
# older A B: exit 0 when release A is older than release B (numeric parts, zero-padded).
older() {
  python3 -c 'import re, sys
def rel(s):
    out = []
    for p in s.split("."):
        m = re.match(r"[0-9]+", p)
        if not m:
            break
        out.append(int(m.group(0)))
    return out
a, b = rel(sys.argv[1]), rel(sys.argv[2])
n = max(len(a), len(b))
sys.exit(0 if a + [0] * (n - len(a)) < b + [0] * (n - len(b)) else 1)' "$1" "$2"
}

# 1. Newest allowed versions: requirements.in with the pins opened (markers kept), bounds as
#    constraints, resolved for every python from the 3.9 floor up.
sed -E 's/^(ruff|mypy|zizmor)==[^ ;#]+/\1/' "$IN" >"$tmp/open.in"
uv pip compile --quiet --python-version 3.9 --universal --no-header --no-annotate \
  -c "$BOUNDS" "$tmp/open.in" -o "$tmp/open.txt"

# Check every tool before changing any file.
for t in ruff mypy zizmor; do
  n=$(grep -cE "^$t==" "$tmp/open.txt" || true)
  if [ "$n" != 1 ]; then
    echo "bump: $t resolves to $n versions across python 3.9 and newer (a release dropped python 3.9?)." >&2
    echo "      Add an upper bound for $t to $BOUNDS, with the reason as a comment, and run this again." >&2
    exit 1
  fi
  grep -qE "^$t==[^ ;#]+" "$IN" || { echo "bump: no '$t==' pin in $IN; restore it, then run this again" >&2; exit 2; }
done

mkdir "$tmp/backup"
cp "$IN" "$tmp/backup/in"; cp "$LOCK" "$tmp/backup/lock"; cp "$PC" "$tmp/backup/pc"

bumped=0
for t in ruff mypy zizmor; do
  new=$(sed -nE "s/^$t==([^ ;\\\\]+).*/\\1/p" "$tmp/open.txt")
  old=$(sed -nE "s/^$t==([^ ;#]+).*/\\1/p" "$IN")
  [ "$new" = "$old" ] && continue
  if older "$new" "$old"; then
    echo "bump: $t stays at $old (newer than the $days-day cooldown allows; newest allowed is $new)" >&2
    continue
  fi
  old_re=$(printf '%s' "$old" | sed 's/\./\\./g')
  sed -E "s/^$t==$old_re([ ;]|\$)/$t==$new\\1/" "$IN" >"$tmp/in"
  replace_with "$IN" "$tmp/in"
  echo "$t $old -> $new"
  bumped=1
done

# 3. Pre-commit installs ruff and mypy itself: keep its pins equal to requirements.in.
for t in ruff mypy; do
  v=$(sed -nE "s/^$t==([^ ;#]+).*/\\1/p" "$IN")
  sed -E "s/\"$t==[^\"]*\"/\"$t==$v\"/" "$PC" >"$tmp/pc"
  replace_with "$PC" "$tmp/pc"
done

if [ "$bumped" = 0 ]; then
  done_ok=1
  echo "bump: ruff, mypy and zizmor are current (releases up to $cutoff, bounds in $BOUNDS)" >&2
  exit 0
fi

# 2. Recompile the lock with the command in its header. uv keeps the existing pins as
#    preferences, so packages the bump does not need to move stay where they are.
uv pip compile --quiet --python-version 3.9 --generate-hashes --universal "$IN" -o "$LOCK"

# Refuse a lock in which any package moved backwards (the cooldown hid a newer pin).
python3 - "$tmp/backup/lock" "$LOCK" <<'PY'
import re, sys

def pins(path):
    out = {}
    with open(path, encoding="utf-8") as fh:
        for m in re.finditer(r"(?m)^([A-Za-z0-9_.-]+)==([^\s;\\]+)", fh.read()):
            out.setdefault(m.group(1).lower(), []).append(m.group(2))
    return out

def rel(s):
    out = []
    for p in s.split("."):
        m = re.match(r"[0-9]+", p)
        if not m:
            break
        out.append(int(m.group(0)))
    return out + [0] * (6 - len(out))

before, after = pins(sys.argv[1]), pins(sys.argv[2])
back = ["%s %s -> %s" % (n, max(before[n], key=rel), max(after[n], key=rel))
        for n in sorted(set(before) & set(after))
        if max(map(rel, after[n])) < max(map(rel, before[n]))
        or min(map(rel, after[n])) < min(map(rel, before[n]))]
if back:
    sys.stderr.write("bump: the recompiled lock moves packages backwards: %s.\n"
                     "      Run this again once they are past the cooldown (LINT_BUMP_COOLDOWN_DAYS).\n"
                     % ", ".join(back))
    sys.exit(1)
PY
done_ok=1
