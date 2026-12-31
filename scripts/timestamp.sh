#!/usr/bin/env bash
# Create and upgrade OpenTimestamps proofs for every post in content/.
# Proofs live in timestamps/, mirroring content/ (content/a/b.md -> timestamps/a/b.md.ots).
# A post is stamped again whenever its bytes change; older proofs stay in git history.
# Only SHA-256 hashes are sent to the public calendar servers, never post text.
set -euo pipefail
cd "$(dirname "$0")/.."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Collect posts with no proof, or whose proof is for different bytes.
todo=()
while IFS= read -r -d '' md; do
  rel="${md#content/}"
  ots_file="timestamps/${rel}.ots"
  if [ -f "$ots_file" ]; then
    current=$(shasum -a 256 "$md" | cut -d' ' -f1)
    recorded=$(ots info "$ots_file" | sed -n 's/^File sha256 hash: //p')
    [ "$recorded" = "$current" ] && continue
  fi
  mkdir -p "$tmp/$(dirname "$rel")"
  cp "$md" "$tmp/$rel"
  todo+=("$rel")
done < <(find content -name '*.md' -print0 | sort -z)

# Stamp them all in one round trip, then move proofs into timestamps/.
if [ ${#todo[@]} -gt 0 ]; then
  (cd "$tmp" && ots stamp "${todo[@]}")
  for rel in "${todo[@]}"; do
    mkdir -p "timestamps/$(dirname "$rel")"
    mv "$tmp/$rel.ots" "timestamps/$rel.ots"
    echo "stamped  content/$rel"
  done
fi

# Upgrade pending proofs to full Bitcoin attestations (possible a few hours after stamping).
pending=()
while IFS= read -r -d '' f; do
  ots info "$f" | grep -q 'BitcoinBlockHeaderAttestation' || pending+=("$f")
done < <(find timestamps -name '*.ots' -print0 2>/dev/null)
upgraded=0
if [ ${#pending[@]} -gt 0 ]; then
  ots upgrade "${pending[@]}" >/dev/null 2>&1 || true   # non-zero while some are still pending
  for f in "${pending[@]}"; do
    ots info "$f" | grep -q 'BitcoinBlockHeaderAttestation' && { echo "upgraded $f"; upgraded=$((upgraded + 1)); }
  done
fi
find timestamps -name '*.ots.bak' -delete 2>/dev/null || true

echo "done: ${#todo[@]} stamped, $upgraded upgraded"
