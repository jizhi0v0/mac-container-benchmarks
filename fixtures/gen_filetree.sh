#!/usr/bin/env bash
# Deterministic 50k-file tree for the metadata-storm test (E3).
# Regenerating is idempotent: if the marker file matches, we leave it alone so
# every arm sees byte-identical content and identical page-cache warmth.
set -euo pipefail

DEST="${1:?usage: gen_filetree.sh <dest>}"
DIRS=250
PER=200          # 250 * 200 = 50,000 files
MARKER="$DEST/.generated-$DIRS-$PER"

if [ -f "$MARKER" ]; then
  echo "filetree already present ($(cat "$MARKER"))"
  exit 0
fi

[ ! -e "$DEST" ] || { echo "Choose a new fixture directory" >&2; exit 1; }
mkdir -p "$DEST"

python3 - "$DEST" "$DIRS" "$PER" <<'PY'
import os, sys, random
dest, dirs, per = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
rnd = random.Random(20260813)          # fixed seed -> reproducible tree
for d in range(dirs):
    # two levels deep, to exercise directory traversal not just one big dir
    p = os.path.join(dest, "d%03d" % d, "sub%d" % (d % 5))
    os.makedirs(p, exist_ok=True)
    for f in range(per):
        # sizes 100B-4KiB: small enough that metadata dominates, which is the
        # regime where virtiofs/gRPC-FUSE actually hurts
        n = rnd.randint(100, 4096)
        with open(os.path.join(p, "f%04d.txt" % f), "wb") as fh:
            fh.write(bytes(rnd.getrandbits(8) for _ in range(min(n, 512))) * (n // 512 + 1))
PY

echo "$DIRS x $PER = $((DIRS*PER)) files" > "$MARKER"
echo "generated $((DIRS*PER)) files in $DEST"
