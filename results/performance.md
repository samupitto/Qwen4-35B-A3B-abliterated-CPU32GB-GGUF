# Decode speed

Protocol. Hardware: AMD Ryzen 7 4800U, 32 GB DDR4-3200, CPU only, 8 threads, Linux.
Power: STAPM / PPT-FAST / PPT-SLOW / PPT-APU all set to 16 W via ryzenadj and read back before every run.
**Watts are SMU-reported package limits/estimates, not wall (outlet) power.**
Governor `performance`, greedy decoding, `-c 32768 -ctk q8_0 -ctv q8_0 -mtprot q2_K --spec-type mtp:n_max=5 -rtr -t 8`,
the release configuration from `scripts/run-server.sh`.

| Set | Workload | tok/s mean (min–max) | ms/pass | Exactness | Date |
|---|---|---|---|---|---|
| SPEED5 | 5 coding prompts × 400 tokens, ABAB×3 | **28.70** (28.54–28.82) | 107.7 | 5/5 IDs+text identical to reference, ×3 | 2026-12-15 |
| wide24 | 24 prompts, 9,592 tokens, ABAB×3 | **26.90** (26.72–27.04) | 106.4 | 24/24 identical, ×3 | 2026-12-15 |
| SPEED5 | same, earlier suite without `LLAMA_DN_S0_FUSE` | 28.34 (28.29–28.39) | 109.1 | 5/5 ×3 | 2026-12-15 |
| wide24 | same, earlier suite without `LLAMA_DN_S0_FUSE` | 26.94 (26.68–27.11) | 106.3 | 24/24 ×3 | 2026-12-15 |

Rows 1–2 are the release configuration. Coding gate 4/4 and tool-call checks 7/7 in the same session.

## Caveats
- SPEED5 and wide24 are **in-sample** prompt sets used during development. Wide24 is the more representative of the two.
- Single machine, fanless chassis; during wide24 runs Tctl reached 100–102 °C (thermal limit 100 °C). All runs stayed output-exact.
- "Exact" = greedy output token IDs and text identical to the reference run of the same stack; it is not a claim of equality with the unquantized model.
