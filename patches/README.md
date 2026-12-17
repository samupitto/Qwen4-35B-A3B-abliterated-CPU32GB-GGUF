# Patches
`0001-qwen4-stack-vs-ik_llama-bc40f75.patch`: full source diff of the tested build against
ik_llama.cpp commit `bc40f75` ("Enroll Qwen4 in the -mtprot option (#3151)"). 24 files, +4,181 / −38.

Apply with `git apply` from the ik_llama.cpp root at `bc40f75`. Checked with `git apply --check` on a fresh
`git archive bc40f75` tree; after applying, all 24 files are byte-identical to the sources of the tested build.
