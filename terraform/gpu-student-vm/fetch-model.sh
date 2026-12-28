#!/usr/bin/env bash
# Download ONE model from Hugging Face into /opt/models, verified and idempotent.
# Runs as root on the GPU VM (or on the Packer builder), never in a student pod:
# student pods have no internet in restricted mode.
#
# Defaults: Qwen/Qwen2-7B-Instruct at a pinned commit (Apache-2.0, no login).
# Override with MODEL_REPO, MODEL_REV, MODEL_DIR.
#
# How it stays safe:
#   - the revision is a commit hash, so the files cannot change under us
#   - every big file is checked against the SHA-256 that Hugging Face lists
#   - files are written as .part and renamed only when correct
#   - a .complete marker is written last; pods wait for it
set -euo pipefail

MODEL_REPO="${MODEL_REPO:-Qwen/Qwen2-7B-Instruct}"
MODEL_REV="${MODEL_REV:-f2826a00ceef68f0f2b946d945ecc0477ce4450c}"
MODEL_DIR="${MODEL_DIR:-/opt/models/$(basename "$MODEL_REPO")}"
HF="https://huggingface.co"

size_of() { wc -c < "$1" | tr -d ' '; }
sha_of() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

if [ -f "$MODEL_DIR/.complete" ]; then
  echo "fetch-model: $MODEL_DIR already complete, nothing to do."
  exit 0
fi

command -v jq >/dev/null || { apt-get update -y && apt-get install -y jq; }
mkdir -p "$MODEL_DIR"

LIST=$(curl -fsSL --retry 5 "$HF/api/models/$MODEL_REPO/tree/$MODEL_REV?recursive=1")
echo "$LIST" | jq -e 'type == "array" and length > 0' >/dev/null || { echo "fetch-model: empty file list for $MODEL_REPO@$MODEL_REV"; exit 1; }

echo "$LIST" | jq -r '.[] | select(.type == "file") | [.path, (.size | tostring), (.lfs.oid // "-")] | @tsv' |
while IFS=$'\t' read -r path size sha; do
  dest="$MODEL_DIR/$path"
  mkdir -p "$(dirname "$dest")"
  if [ -f "$dest" ] && [ "$(size_of "$dest")" = "$size" ]; then
    echo "ok (already there)  $path"
    continue
  fi
  echo "download            $path ($size bytes)"
  curl -fsSL --retry 5 --retry-delay 5 -C - -o "$dest.part" "$HF/$MODEL_REPO/resolve/$MODEL_REV/$path"
  [ "$(size_of "$dest.part")" = "$size" ] || { echo "fetch-model: wrong size for $path"; exit 1; }
  if [ "$sha" != "-" ]; then
    got=$(sha_of "$dest.part")
    [ "$got" = "$sha" ] || { echo "fetch-model: SHA-256 mismatch for $path"; rm -f "$dest.part"; exit 1; }
  fi
  mv "$dest.part" "$dest"
done

chmod -R a+rX "$MODEL_DIR"
date -u +%FT%TZ > "$MODEL_DIR/.complete"
echo "$MODEL_REPO@$MODEL_REV" >> "$MODEL_DIR/.complete"
echo "fetch-model: done -> $MODEL_DIR"
