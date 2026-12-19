# Qwen4-35B-A3B-abliterated-CPU32GB-GGUF

![badges](https://img.shields.io/badge/CPU-only-blue) ![ctx](https://img.shields.io/badge/context-48k-purple) ![RAM](https://img.shields.io/badge/RAM-32GB-green) ![GGUF](https://img.shields.io/badge/GGUF-MIX--Q4__K-yellow)

**A 35B MoE that runs on a small GPU-less mini-PC:** 28.70 tok/s decode (SPEED5, in-sample) on a Ryzen 7 4800U at a 16 W SMU cap, 32 GB RAM, 48k context, no GPU offload. HumanEval 148/164. Weights ~30 GB, trunk resident ~18 GiB, PLE table file-backed.

![Decode chart](chart.svg)

## Quickstart
```bash
hf download samupitto/Qwen4-35B-A3B-abliterated-CPU32GB-GGUF --local-dir ./qwen4-cpu32gb
git clone https://github.com/samupitto/Qwen4-35B-A3B-abliterated-CPU32GB-GGUF
cd Qwen4-35B-A3B-abliterated-CPU32GB-GGUF
# follow README build, then scripts/run-server.sh serves OpenAI-compatible endpoint at 48k
```
Requirements: Linux x86-64 AVX2, 32 GB RAM, ~31 GB disk, patched ik_llama.cpp from GitHub repo (mainline lacks IQ3_K). Abliterated base: review outputs.

## Try / report your hardware
Post your CPU, RAM, threads, power cap and tok/s in Discussions. Same-protocol numbers welcome; no baseline comparisons claimed here.


Runtime patch, scripts and measurements for running **Qwen4-35B-A3B (abliterated)** as a mixed-precision GGUF
on CPU with [ik_llama.cpp](https://github.com/ikawrakow/ik_llama.cpp) (commit `bc40f75`).
The weights are on Hugging Face: `samupitto/Qwen4-35B-A3B-abliterated-CPU32GB-GGUF`.

Tested on one machine: AMD Ryzen 7 4800U (8 cores, Zen 2, AVX2), 32 GB DDR4-3200, CPU only, 8 threads, Linux.

## Runs on small GPU-less hardware
Everything here was measured on **one mini-PC with a 15 W-class laptop chip and no GPU**:
- AMD Ryzen 7 4800U (Zen 2, 8 cores / 16 threads, laptop APU), 32 GB DDR4-3200.
- CPU-only inference, 8 threads. No GPU or iGPU offload was used.
- Power is the SMU package limit (STAPM/FAST/SLOW/APU) set with ryzenadj and read back before each run. These are SMU-reported values, **not wall power**.
- The chassis is a small fanless-class box, so cooling matters: Tctl peaked at about 102 °C during 16 W runs and 104.5 °C at 25 W, and the SMU throttles at its 100 °C limit.

| Measurement (greedy, release configuration) | 16 W cap | 25 W cap |
|---|---:|---:|
| Decode, SPEED5 (5 coding prompts, in-sample) | **28.70 tok/s** | 30.50 tok/s (single run) |
| Decode, wide24 (24 prompts, in-sample) | **26.90 tok/s** | 29.17 tok/s (single run) |
| Decode at context depth 16k / 24k / 32k / **48k** | 25.35 / 24.59 / 24.57 / **23.58 tok/s** | — |
| Prefill, pooled pp128/512/2048 (prefill-benchmark build and env) | 52.2 tok/s | — |
| Prefill in the release server at 16k–48k depth | 41.8–42.9 tok/s | — |

Memory:
- Weights are 30.36 GB on disk: trunk shard 18.84 GB plus PLE table 11.52 GB.
- The trunk is resident (about 18 GiB after repack). The PLE table stays file-backed and is read through the page cache.
- KV cache (q8_0) at 48k takes 564 MiB for the main model plus 51 MiB for the MTP layer, about 12.8 KiB per token, ≈ 0.6 GiB.
- It fits in 32 GB of system RAM. The server's prompt cache (`--cache-ram`, default 8 GiB) is an upper bound you can lower.

What this means in practice: on a 15 W-class laptop chip with no datacenter GPU, a single user can run an interactive coding agent with output faster than reading speed. Long unattended agent work also runs: the partial SWE-bench Lite run worked through 43 repository tasks over about a day, while sharing the CPU with other jobs.

Caveats:
- SPEED5 and wide24 were used during development, so they are in-sample.
- HumanEval (90.24%, see below) is the out-of-sample check.
- KLD and top-1 are measured against the abliterated UD-IQ4_XS base, not against BF16.
- No same-protocol baseline was run for other models or hardware, so this card makes no such comparisons.

## Results
| What | Number | Notes |
|---|---|---|
| Decode, SPEED5 (5 coding prompts) | **28.70 tok/s** | in-sample prompts, greedy, output identical to reference run |
| Decode, wide24 (24 prompts) | **26.90 tok/s** | in-sample prompts, the more representative set |
| Decode at 48k context depth | **23.58 tok/s** | single run, 512-token greedy decode |
| HumanEval pass@1 | **148/164 = 90.24%** | greedy, thinking off, max 512 new tokens |
| KLD / same top-1 vs source quant | **0.0997 / 93.53%** | reference = source UD-IQ4_XS quant, **not BF16** |
| SWE-bench Lite | **PARTIAL: 20 resolved of 43/300 attempted** | incomplete run, not a benchmark score |

Measurement protocol: SMU power limits STAPM/FAST/SLOW/APU = 16 W set with ryzenadj and read back before each run
(SMU-reported values, not wall power), governor `performance`. SPEED5/wide24 were development prompt sets;
HumanEval is the only out-of-sample workload. Top-1 agreement 93.53% is below our own 93.7% quality gate (a
deliberate speed/quality trade-off), so this quant is not lossless. Single machine, single run sets.
Full tables and caveats: [`results/`](results/).

## How the model is built
Facts below are read from the GGUF metadata and tensor list.

**Architecture (`qwen4exp`)**: 40 transformer layers plus 1 multi-token-prediction (MTP) layer (`blk.40`), hidden size 2048.
- **Token mixing, hybrid:** 30 layers are Gated DeltaNet linear attention (recurrent state, constant cost per
  token); every 4th layer (10 layers: 3, 7, …, 39) is full softmax attention with 16 query heads / 2 KV heads and
  a small attention indexer. Only the 10 attention layers (+ MTP layer) keep a KV cache, so long context is cheap
  in memory.
- **MoE FFN in every layer:** 256 routed experts, 8 active per token (expert FFN width 512), plus one shared expert.
  About 3B parameters are active per token out of ~35B.
- **Hyper-connections:** `hc_*` tensors (width 8192 = 4 × hidden) wrap each attention and FFN block.
- **PLE n-gram table:** a hashed per-layer embedding table (trigram, 8 hash heads, 160,003,584 rows × 128) feeds
  layer 1. It is 11.52 GB and lives in shard 2.

**Quantization recipe (`MIX-Q4_K`)**, derived from the abliterated UD-IQ4_XS release with an imatrix:

`MIX-Q4_K` is this release's recipe label. It names the largest routed-expert type by bytes: Q4_K 37%, IQ4_XS 35%, IQ3_K 28%, about 4.06 bpw on average across the experts. The table below gives the exact type of every component.

| Component | Tensors | Type | Size |
|---|---|---|---:|
| Routed experts, down | `ffn_down_exps`, layers 0–39 | Q4_K | 6.04 GB |
| Routed experts, gate/up, outer layers | `ffn_gate/up_exps`, 20 of the 40 layers | IQ4_XS | 5.70 GB |
| Routed experts, gate/up, middle layers | `ffn_gate/up_exps`, layers 10–29 | IQ3_K | 4.61 GB |
| MTP layer (`blk.40`), all weights | experts, attention, `nextn.*` | Q5_K | 0.58 GB |
| DeltaNet input projection | `attn_qkv_gate` | Q5_K | 0.52 GB |
| DeltaNet output, attention q/k/v/o, shared experts, hyper-connections | | Q4_K | 0.56 GB |
| Token embedding | `token_embd` | Q5_K | 0.35 GB |
| Output head | `output` | Q4_K | 0.29 GB |
| Routers | `ffn_gate_inp` | F32 (used as BF16 at runtime, bit-exact) | 0.09 GB |
| PLE projections, attention indexer | | BF16 | 0.07 GB |
| PLE n-gram table (shard 2) | `per_layer_token_embd` | IQ4_NL | 11.52 GB |

`IQ3_K` is an ik_llama.cpp type: **mainline llama.cpp cannot load this file.**

## How the runtime works
The release runs one configuration, `scripts/run-server.sh` (48k context). Every item below is enabled in it.
- **Deferred PLE (`-dple`):** the 11.5 GB n-gram table is not loaded into RAM; it stays memory-mapped and only the
  rows a prompt hashes to are read (page cache).
- **Run-time repack (`-rtr`):** the dense trunk is repacked into interleaved CPU layouts at load. Routed experts and the
  MTP layer keep their file layout (`LLAMA_RTR_SKIP`).
- **MTP self-speculation (`--spec-type mtp:n_max=5`):** the built-in MTP layer drafts up to 5 tokens. The main model
  checks them in one batch and keeps the longest prefix that matches its own greedy choice. The draft output head is
  requantized to Q2_K (`-mtprot q2_K`). It only scores a "hot" subset of vocabulary rows (`py65536.txt`, plus rows added at
  runtime) through a low-rank screen (`dbasis256.bin`).
- **Guarded low-rank output head (`scr512.bin`):** a 4-bit low-rank screen estimates all 248,320 logits. The best
  candidates are then rescored exactly, and any row whose screen value could still beat the best exact logit is
  rescored too. Greedy argmax is exact by construction. If the guard cannot be satisfied, it falls back to the full head.
- **DeltaNet speculation support:** a rejected draft rolls the recurrent state back by replaying the accepted tokens
  (`LLAMA_DN_REPLAY`). The t=0 state write is fused into the update kernel (`LLAMA_DN_S0_FUSE`), and state copies
  use non-temporal stores (`*_NTCOPY`).
- **KV cache q8_0**, `-c 49152` (48k). Only 11 layers have KV, so 48k costs about 0.56 GiB of KV.
- **Smaller items:** BF16 routers (used only when bit-exact), cached decode graphs, AVX2 argmax, in-place verify
  logits, faster KV mask build.

**Exactness gates.** Every optimization was accepted only if greedy output token IDs and text were identical to the
reference run of the stack without it (5/5 SPEED5 prompts, 24/24 wide prompts, coding gate 4/4, tool calls 7/7).
"Exact" means identical to that reference. It does not mean identical to the BF16 model.

## Memory footprint (48k config, measured from the server log)
| Item | Size |
|---|---:|
| Files on disk (shard 1 + shard 2) | 18.84 + 11.52 = **30.36 GB** |
| Resident model buffer (shard 1 after repack) | 17.96 GiB |
| PLE table (deferred, file-backed page cache, partially touched) | 10.73 GiB mapped |
| KV cache, 48k, q8_0 (main model) | 0.56 GiB |
| Compute buffers (main + MTP) | ~0.7 GiB |
| Server prompt cache (`--cache-ram`, default 8 GiB, upper bound) | ≤ 8 GiB |

Requirements: x86-64 with AVX2, **32 GB RAM** (tested), ~31 GB of disk for the GGUF files (fast SSD recommended,
because PLE rows are read from it), 8 threads, the patched ik_llama.cpp build below. On a 32 GB machine you can
lower `--cache-ram` if memory gets tight.

## Build
```bash
git clone https://github.com/ikawrakow/ik_llama.cpp
cd ik_llama.cpp && git checkout bc40f75
git apply /path/to/Qwen4-35B-A3B-abliterated-CPU32GB-GGUF/patches/0001-qwen4-stack-vs-ik_llama-bc40f75.patch
cmake -B build -DCMAKE_BUILD_TYPE=Release        # GGML_NATIVE=ON (default): tuned to the build CPU
cmake --build build -j8 --target llama-server
```

## Download and verify
Put both GGUF shards in one directory and the three runtime artifacts in `artifacts/` next to them
(this matches the Hugging Face repo layout). Then:
```bash
scripts/verify.sh --models /path/to/model --artifacts /path/to/model/artifacts
```

## Run (OpenAI-compatible endpoint)
```bash
scripts/run-server.sh --bin ik_llama.cpp/build/bin/llama-server \
  --model /path/to/model/Qwen4-35B-A3B-abliterated-v1.0-MIX-Q4_K-00001-of-00002.gguf \
  --port 8080
scripts/run-server.sh --model x.gguf --dry-run     # print the exact env + command only
```
The server exposes `http://127.0.0.1:8080/v1/chat/completions` (OpenAI-compatible, Jinja chat template). It has been
used with `curl` and with the Pi coding agent. An example Pi provider entry (`~/.pi/agent/models.json`; set `id` to
the model path or name your server reports):
```json
{"providers": {"qwen4": {"baseUrl": "http://127.0.0.1:8080/v1", "api": "openai-completions", "apiKey": "local",
  "models": [{"id": "qwen4", "contextWindow": 49152, "maxTokens": 4096}]}}}
```
48k is the tested runtime setting, not a model limit. The GGUF declares `context_length = 1048576`, and nothing
beyond 64k was tested.

Power limits are never touched unless you pass `--apply-power WATTS`. That option saves the current SMU limits, sets
them with `ryzenadj` (sudo), and restores them on exit. It was tested on one 4800U only.

## Patch
`patches/0001-…patch` is the full source diff against ik_llama.cpp `bc40f75`: 24 files, +4,181 / −38. It applies
cleanly with `git apply`, and the result is byte-identical to the tested build's sources. It still contains
diagnostic and rejected-experiment code paths. They are off unless their environment variable is set; a cleanup
is planned.

## License
Code and patch: MIT (`LICENSE`, includes the ggml / llama.cpp / ik_llama.cpp notices). Weights: Apache-2.0
(see the Hugging Face card). Details in `NOTICE`.
