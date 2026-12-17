#!/usr/bin/env bash
# verify.sh - sha256 check of the model shards, the runtime artifacts, or this repo.
#
#   scripts/verify.sh --models DIR      check both GGUF shards in DIR
#   scripts/verify.sh --artifacts DIR   check scr512.bin, dbasis256.bin, py65536.txt in DIR
#   scripts/verify.sh --repo            check repo files against SHA256SUMS
#
# Read-only. Hashing ~30 GB of GGUF takes minutes; runs at low CPU/IO priority.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOW=(nice -n 19)
command -v ionice >/dev/null 2>&1 && LOW+=(ionice -c3)

MODEL_SUMS='631c1eb041ccea25930fa998588fd329aca6e37ff22a37ba25679964ae06b4a6  Qwen4-35B-A3B-abliterated-v1.0-MIX-Q4_K-00001-of-00002.gguf
419b93856e79a6f2338160d98d3b6b75042c57786af92c3010405b7b808dc4b4  Qwen4-35B-A3B-abliterated-v1.0-MIX-Q4_K-00002-of-00002.gguf'
ART_SUMS='36f5b16303b25573f2926beb9ea19c7f232880f57beac8bdc215fc0a392cbe43  scr512.bin
54df10bde353496a7277377b5b09bc7f38f16310d44b67619e83264b729f32db  dbasis256.bin
18364d6ef93a74b9f6c40c5b540660a83d32149529c686ed1c4b89a9e8b8df0b  py65536.txt'

check_dir() { # dir sums
  local dir="$1" sums="$2"
  [[ -d "$dir" ]] || { echo "error: not a directory: $dir" >&2; return 1; }
  ( cd "$dir" && "${LOW[@]}" sha256sum -c - <<<"$sums" )
}

[[ $# -ge 1 ]] || { sed -n '2,8p' "$0"; exit 2; }
rc=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --models)    check_dir "$2" "$MODEL_SUMS" || rc=1; shift 2 ;;
    --artifacts) check_dir "$2" "$ART_SUMS" || rc=1; shift 2 ;;
    --repo)      ( cd "$HERE" && sha256sum -c SHA256SUMS ) || rc=1; shift ;;
    -h|--help)   sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
[[ $rc -eq 0 ]] && echo "verify: OK" || echo "verify: FAILED" >&2
exit $rc
