# SWE-bench Lite — PARTIAL / INCOMPLETE (not a benchmark result)

| Tasks attempted | Resolved | Rate on attempted |
|---:|---:|---:|
| 43 / 300 | 20 | 46.5% |

- **Incomplete:** the run was paused after 43 of 300 tasks. The 43 are not a random sample; the rate above does
  **not** estimate the full-set score.
- 16 W SMU limits, ctx 32k, KV q8_0, MTP n5, release configuration (same environment as `scripts/run-server.sh`). Agent: a mini-swe-agent based harness with
  added context compaction, loop breaker and auto-submit (not stock mini-swe-agent). Resolution judged by the
  official `swebench` evaluation harness.
- Some tasks ran while other heavy jobs shared the CPU, so timing-related outcomes (context overflow, step limits)
  may be affected.
