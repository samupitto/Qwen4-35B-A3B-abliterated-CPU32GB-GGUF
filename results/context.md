# Context length: decode speed vs depth

Recommended / tested runtime config: **48k (`-c 49152`)**, KV cache q8_0.

| Context depth | tg512 tok/s | Draft acceptance | ms/pass |
|---:|---:|---|---:|
| 16k | 25.35 | 390/422 | 165.6 |
| 24k | 24.59 | 383/433 | 161.4 |
| 32k | 24.57 | 378/412 | 155.5 |
| **48k** | **23.58** | 381/424 | 165.8 |

Protocol: measured 2026-12-17, SMU power limits 16 W (STAPM/FAST/SLOW/APU), release configuration, server started with a larger `-c` and the prompt
extended in 4k chunks through the prompt cache; greedy 512-token decode at each depth after cooldown.
One text per depth, n=1 per depth.

## Caveats
- A 64k point was measured but is **not reported as a speed**: its tok/s was inflated by unusually high draft
  acceptance on that continuation; per-pass cost rose about 20% between 48k and 64k.
- 48k is the tested/recommended runtime setting, **not a model limit**. The GGUF metadata declares
  `context_length = 1048576`; nothing beyond 64k was tested here.
- Prefill at these depths is slow on this CPU (cold prefill of 24k tokens is minutes). See prefix restore below.

## Prefix restore from SSD (slot save/restore, exact)
With the slot sidecar trimmed to the last 2 context checkpoints, restore in a fresh server process with page cache dropped:

| Context | Slot file | Time to first token |
|---:|---:|---:|
| 24k | 0.56 GB | 0.702 s |
| 64k | 1.17 GB | 1.24 s |

Continuations after restore were token-identical to the original (16/16 tokens).
