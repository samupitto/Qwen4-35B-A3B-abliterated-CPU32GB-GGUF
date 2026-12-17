#!/usr/bin/env bash
# run-server.sh - start the patched ik_llama.cpp llama-server with the tested 48k config.
#
# Tested config: ctx 49152, KV q8_0, MTP self-speculation n_max=5, -dple -rtr,
# -mtprot q2_K, LLAMA_DN_S0_FUSE=1, 8 threads, greedy-exact patches.
#
# Needs the 3 runtime artifacts (scr512.bin, dbasis256.bin, py65536.txt) in
# --artifacts DIR (default: <model dir>/artifacts, the Hugging Face repo layout).
#
# Power limits are NOT touched unless you pass --apply-power WATTS. With it the
# script reads the current SMU limits with ryzenadj, sets STAPM/FAST/SLOW/APU to
# WATTS, and restores the previous values on exit. This writes to the SMU of an
# AMD Ryzen mobile APU via ryzenadj (needs sudo). Use at your own risk.
set -euo pipefail

usage() {
  cat <<'EOF'
usage: run-server.sh --model SHARD1.gguf [options]
  --model PATH        path to the -00001-of-00002.gguf shard (shard 2 must sit next to it)
  --bin PATH          llama-server binary (default: ./build/bin/llama-server)
  --host ADDR         bind address (default 127.0.0.1)
  --port N            port (default 8080)
  --ctx N             context size (default 49152 = tested 48k config)
  --threads N         threads (default 8)
  --artifacts DIR     dir with scr512.bin, dbasis256.bin, py65536.txt
                      (default: <model dir>/artifacts)
  --apply-power W     set SMU power limits to W watts via ryzenadj, restore on exit
  --ryzenadj PATH     ryzenadj binary (default: ryzenadj in PATH)
  --dry-run           print env + command, do not start anything
  -- ARGS...          extra arguments passed to llama-server
EOF
}

MODEL=""; BIN="./build/bin/llama-server"; HOST="127.0.0.1"; PORT="8080"
CTX="49152"; THREADS="8"; ARTIFACTS=""; POWER=""
RYZENADJ="ryzenadj"; DRY=0; EXTRA=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --model) MODEL="$2"; shift 2 ;;
    --bin) BIN="$2"; shift 2 ;;
    --host) HOST="$2"; shift 2 ;;
    --port) PORT="$2"; shift 2 ;;
    --ctx) CTX="$2"; shift 2 ;;
    --threads) THREADS="$2"; shift 2 ;;
    --artifacts) ARTIFACTS="$2"; shift 2 ;;
    --apply-power) POWER="$2"; shift 2 ;;
    --ryzenadj) RYZENADJ="$2"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    --) shift; EXTRA=("$@"); break ;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

[[ -n "$MODEL" ]] || { echo "error: --model is required" >&2; usage >&2; exit 2; }
if [[ $DRY -eq 0 ]]; then
  [[ -f "$MODEL" ]] || { echo "error: model not found: $MODEL" >&2; exit 1; }
  [[ -x "$BIN" ]] || { echo "error: llama-server not found/executable: $BIN" >&2; exit 1; }
fi

# ---- environment -----------------------------------------------------------
[[ -n "$ARTIFACTS" ]] || ARTIFACTS="$(dirname -- "$MODEL")/artifacts"
for f in scr512.bin dbasis256.bin py65536.txt; do
  [[ $DRY -eq 1 || -f "$ARTIFACTS/$f" ]] || { echo "error: missing $ARTIFACTS/$f (see --artifacts)" >&2; exit 1; }
done
ENVV=(
  # Gated DeltaNet layers: fused t=0 state write, rollback by replay, non-temporal state copies
  LLAMA_DN_S0_FUSE=1 LLAMA_DN_REPLAY=1 LLAMA_DN_NTCOPY=1 LLAMA_HC_NTCOPY=1
  # MTP draft: sparse hot-row draft head (+ rows added at runtime), low-rank screened draft logits
  LLAMA_DRAFT_HEAD_ROWS="$ARTIFACTS/py65536.txt" LLAMA_DRAFT_HEAD_DYNAMIC=1 LLAMA_DRAFT_HEAD_MAX=73728
  LLAMA_DRAFT_SPARSE=1 LLAMA_DRAFT_SPARSE_UPD=1
  LLAMA_DRAFT_LR="$ARTIFACTS/dbasis256.bin" LLAMA_DRAFT_LR_G=10
  # guarded low-rank output head (greedy-exact screen + exact rescoring)
  LLAMA_HEAD_LR="$ARTIFACTS/scr512.bin" LLAMA_HEAD_LR_K=256 LLAMA_HEAD_LR_G=12
  # cached decode graphs, vector argmax, verify logits read in place, faster KV mask build
  LLAMA_GRAPH_SLOTS=6 LLAMA_GREEDY_AVX2=1 LLAMA_LOGITS_ALIAS=1 LLAMA_MASK_VIS=1
  # routers as BF16 (only when bit-exact), repack split views, Q5 repacked dot product,
  # and -rtr leaves routed experts + the MTP layer (blk.40) in their file type
  LLAMA_ROUTER_BF16=1 LLAMA_RTR_VIEWS=1 LLAMA_Q5R4_1MADD=1 "LLAMA_RTR_SKIP=_exps,blk.40."
)

CMD=("$BIN" --host "$HOST" --port "$PORT" -m "$MODEL" --jinja -np 1 -dple
     -c "$CTX" -ctk q8_0 -ctv q8_0 -t "$THREADS" -mtprot q2_K
     --spec-type mtp:n_max=5 -rtr "${EXTRA[@]}")

if [[ $DRY -eq 1 ]]; then
  echo "# power=${POWER:-untouched} artifacts=$ARTIFACTS"
  printf 'env'; printf ' %q' "${ENVV[@]}"; printf ' \\\n  '; printf '%q ' "${CMD[@]}"; echo
  exit 0
fi

# ---- optional power limits -------------------------------------------------
# ryzenadj -i prints a table: "| STAPM LIMIT | 16.000 | stapm-limit |".
# SMU reads are occasionally transient-failing, so retry and refuse to write
# anything if the current limits cannot be read (nothing to restore to).
SAVED=()
read_limits() {
  local out i
  for i in 1 2 3 4 5; do
    out=$(sudo -n "$RYZENADJ" -i 2>/dev/null) || { sleep 1; continue; }
    local st fa sl ap
    st=$(awk -F'|' '/STAPM LIMIT/{gsub(/ /,"",$3);print $3;exit}' <<<"$out")
    fa=$(awk -F'|' '/PPT LIMIT FAST/{gsub(/ /,"",$3);print $3;exit}' <<<"$out")
    sl=$(awk -F'|' '/PPT LIMIT SLOW/{gsub(/ /,"",$3);print $3;exit}' <<<"$out")
    ap=$(awk -F'|' '/PPT LIMIT APU/{gsub(/ /,"",$3);print $3;exit}' <<<"$out")
    if [[ "$st" =~ ^[0-9]+(\.[0-9]+)?$ && "$fa" =~ ^[0-9]+(\.[0-9]+)?$ && "$sl" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
      echo "$st $fa $sl ${ap:-}"; return 0
    fi
    sleep 1
  done
  return 1
}
to_mw() { awk -v w="$1" 'BEGIN{printf "%d", w*1000+0.5}'; }
set_limits() { # stapm fast slow apu (watts)
  local args=(--stapm-limit="$(to_mw "$1")" --fast-limit="$(to_mw "$2")" --slow-limit="$(to_mw "$3")")
  [[ -n "${4:-}" ]] && args+=(--apu-slow-limit="$(to_mw "$4")")
  sudo -n "$RYZENADJ" "${args[@]}" >/dev/null
}
restore_power() {
  if [[ ${#SAVED[@]} -ge 3 ]]; then
    echo "[run-server] restoring power limits: ${SAVED[*]} W" >&2
    set_limits "${SAVED[@]}" || echo "[run-server] WARNING: restore failed, check limits manually: ${SAVED[*]} W" >&2
  fi
}

if [[ -n "$POWER" ]]; then
  [[ "$POWER" =~ ^[0-9]+(\.[0-9]+)?$ ]] || { echo "error: --apply-power needs watts, e.g. 16" >&2; exit 2; }
  cat >&2 <<EOF
[run-server] WARNING: --apply-power writes SMU power limits on this machine via ryzenadj
             (sudo). Tested only on a Ryzen 7 4800U. Wrong limits can cause throttling or
             instability. Current limits are saved and restored when this script exits.
EOF
  if ! cur=$(read_limits); then
    echo "error: could not read current power limits; refusing to change them" >&2; exit 1
  fi
  read -r -a SAVED <<<"$cur"
  echo "[run-server] saved limits (W): ${SAVED[*]}; setting all to $POWER W" >&2
  trap restore_power EXIT
  set_limits "$POWER" "$POWER" "$POWER" "$POWER"
  if now=$(read_limits); then echo "[run-server] readback (W): $now" >&2
  else echo "[run-server] WARNING: readback failed" >&2; fi
fi

# ---- run (not exec, so the EXIT trap can restore power) ---------------------
child=0
on_sig() { [[ $child -ne 0 ]] && kill -TERM "$child" 2>/dev/null; }
trap on_sig INT TERM
env "${ENVV[@]}" "${CMD[@]}" &
child=$!
set +e
wait "$child"; rc=$?
[[ $rc -gt 128 ]] && wait "$child" 2>/dev/null
exit "$rc"
