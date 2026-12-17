# Quality

## HumanEval (full, 164 problems)
**pass@1 = 148/164 = 90.24%**, greedy (temperature 0), thinking OFF, max 512 new tokens, SMU power limits 16 W. Measured 2026-12-15 on the release configuration minus `LLAMA_DN_S0_FUSE` (that kernel fusion was later verified output-identical, so greedy outputs are unchanged).
- Official openai/human-eval problems and `check()` tests, 3 s timeout. Sandbox lighter than the official one (no `reliability_guard`).
- 13 tasks hit the 512-token cap; 6 of those failed (some with truncated, syntactically invalid code). This is part of the fixed protocol; nothing was rerun.
- Compare with other published HumanEval scores only with these settings in mind.

## KL divergence vs the source quant
Corpus: 32 chunks × 512 tokens of code.
| Candidate | Reference | Mean KLD | Same top-1 |
|---|---|---|---|
| This release (MIX-Q4_K) | SC117 Qwen4-35B-A3B abliterated UD-IQ4_XS (the quant it was derived from) | **0.099713 ± 0.003736** | **93.529 ± 0.272 %** |

- The reference is a 4-bit quant, **not the original BF16 weights**. KLD vs BF16 was not measured.
- Top-1 agreement 93.53% is **below** the 93.7% internal quality gate; the speed/quality trade-off was accepted deliberately.
- Do not read this as "lossless".
