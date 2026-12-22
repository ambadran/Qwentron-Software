# llama-server command — flag by flag

The exact command as run on the profile rig (X99 + 3090 + 5070 Ti, Qwen3.8-27B, 2026-12):

```bash
/home/mr-a-717/llama.cpp/llama.cpp-cuda/llama.cpp2/build-cuda/bin/llama-server \
  -m /home/mr-a-717/local_models/qwen3.8-27B-UD-Q8_K_L/Qwen3.8-27B-UD-Q8_K_L.gguf \
  --mmproj /home/mr-a-717/local_models/qwen3.8-27b-mmproj-F16/mmproj-F16.gguf \
  --image-min-tokens 1024 \
  --load-mode dio \
  --split-mode layer \
  --tensor-split 26,14 \
  -c 240000 \
  -np 2 \
  -ngl 999 \
  -fa on \
  -b 2048 -ub 256 \
  -ctk q8_0 -ctv q8_0 \
  --kv-unified \
  --cache-ram 57344 \
  --ctx-checkpoints 6 \
  --spec-type draft-mtp \
  --spec-draft-n-max 2 \
  --api-key <redacted — lives in the systemd unit environment> \
  --jinja \
  --host 0.0.0.0 \
  --port ${PORT}
```

This section explains **why** each bit was chosen. Numbers for the profile rig: 40 GB combined VRAM (24 GB RTX 3090 + 16 GB RTX 5070 Ti), 64 GB host RAM, ~29 GB model weights, ~8 GB KV pool.

## The model

| Flag | Why |
|---|---|
| `-m <model>.gguf` | The weights: Qwen3.8-27B in UD-Q8_K_L quantization (~29 GB). Q8 ≈ near-lossless at ~half of f16 size — the highest fidelity that still fits 27B + 240k context into 40 GB of VRAM with headroom for the KV pool. (Q4 would buy context headroom at a quality cost the design rules out.) |
| `--mmproj <mmproj>.gguf` | The multimodal (vision) projector — connects the vision encoder to the LLM. Required for image input (screenshots, photos in chat). Kept at F16: it is small and the vision path is more quantization-sensitive than the text model. |
| `--image-min-tokens 1024` | Floor for the token budget of image embeddings — prevents small images being squeezed into too few tokens (detail loss) while bounding the cost of large images. 1024 is the working value. |

## Loading & placement

| Flag | Why |
|---|---|
| `--load-mode dio` | Direct I/O: the model is read straight from disk, bypassing the OS page cache. (a) A ~29 GB read does not pollute the page cache — critical on a host running OOM-adjacent (64 GB RAM, 56 GiB reserved for the session cache); (b) sequential direct reads are fast on NVMe. ⚠ Forward note (project research): for a future engram/PLE model (Qwen4-35B-A3B) the load strategy changes to `--load-mode mmap --lazy-mode on -ot per_layer_token_embd=CPU` — load mode is model-dependent; `dio` is right for this GGUF. |
| `--split-mode layer` | Split the model across GPUs **by whole layers** (each layer lives entirely on one card) instead of by rows (slicing each layer's matrices across cards). Layer mode keeps per-layer cross-GPU traffic minimal — the right choice for two discrete cards on Gen3 links. |
| `--tensor-split 26,14` | The **weight ratio** across the two GPUs — 26:14 ≈ 65/35, *not* a layer count. The 3090 (24 GB) takes the larger share, the 5070 Ti (16 GB) the smaller. Why not exactly VRAM-proportional (60/40): the split must leave room on *both* cards for the KV pool + CUDA overhead after the weights. 26:14 is the value verified to boot cleanly with zero CPU offload. If the cards change, re-derive it. |
| `-ngl 999` | Offload **all** layers to GPU — this rig runs with zero CPU offload, full stop. With 40 GB VRAM and a ~29 GB model + ~8 GB KV, everything fits in VRAM; CPU offload would crater prompt speed (DDR4 vs GDDR bandwidth). Side note: the boot log shows `--fit` (the default-on auto-fit safety net) *refusing* to shrink anything because `-ngl` is user-pinned — expected on a zero-headroom rig. |

## Context & concurrency

| Flag | Why |
|---|---|
| `-c 240000` | Context window: 240k tokens. The model's native context is 262,144; 240k is the pool size that fits in VRAM after the weights. With `--kv-unified`, this is the **shared total** across all slots. (The Hermes client-side `context_length: 240128` is the same window.) ⚠ VRAM headroom is ~0 GB on this rig — raising `-c` requires more VRAM or a cheaper KV. |
| `-np 2` | 2 parallel slots = 2 concurrent conversations. The KV budget is shared (see `-c`), so slot 2 is not "free" — the two sessions share the 240k-token pool. Chosen so the main session + one other (a second Hermes surface, an experiment) can run without cold starts. |
| `--ctx-checkpoints 6` | Up to 6 context checkpoints per slot: snapshots of the non-reconstructible partial state (the model's DeltaNet recurrent state) for **turn rollback**, min spacing 8192 tokens (`-cms`). Not a copy of the KV cache. Lives inside the `--cache-ram` budget. Lets Hermes roll a conversation back a turn without re-prefilling. |

## VRAM economy (the "famous trick")

| Flag | Why |
|---|---|
| `-fa on` | Flash attention — computes attention without materializing the full attention matrix; the big win is **KV cache efficiency** that lets a 240k context fit in the remaining VRAM. Not optional at 240k. |
| `-ctk q8_0 -ctv q8_0` | Quantize the KV cache: K and V stored 8-bit. Halves KV VRAM vs f16 at negligible quality impact. The arithmetic: Qwen3.8-27B is a **hybrid linear-attention** model — only 16 of its 64 layers (4 KV heads × 256 dim) store per-token KV → ~32 KB/token at q8_0 → 240k tokens ≈ **8 GB** instead of ~16 GB at f16. This is what makes 27B + 240k possible on 40 GB total. |
| `--kv-unified` | One **unified** KV pool (the full `-c` tokens) **shared** across all slots, instead of per-slot pools. (a) VRAM is a shared total — one 240k pool lets sessions of very different sizes coexist; (b) it is a **prerequisite** for the idle-session cache: without `--kv-unified`, idle-slot caching is silently disabled. Always paired. |
| `-b 2048 -ub 256` | Prompt batch (2048) and micro-batch (256): how much prompt text is processed per step — larger batches = faster prefill, sized to fit the compute buffer in VRAM. (The boot log shows a `cudaMalloc` retry during MTP draft-context creation at `-b 2048` — the compute buffer sits right at the VRAM limit and self-recovers via the pipeline-parallelism fallback. Acceptance criterion for the third card: a boot log with **zero** cudaMalloc failures.) |
| `--cache-ram 57344` | A **host-RAM** session cache: 56 GiB of system RAM (of 64 GB) reserved for *idle* sessions. When a slot goes idle, its KV state is saved to RAM; when it becomes active again it is **re-injected** into the VRAM pool — millisecond resume, no re-prefill. Past the budget, the oldest cached session is evicted → full re-prefill on return. ⚠ Common misconception: this does **not** move the *active* KV to RAM — active KV always stays in VRAM — and on NVIDIA hardware RAM and VRAM are physically separate, so it costs zero VRAM. Why 57344: ≈ 87% of the board's 64 GB (the rest: OS, Docker, page cache) ≈ 7 warm full-240k sessions. ⚠ This is also what makes the periodic OOM kills possible (64 GB − 56 GiB ≈ zero headroom) — the permanent fix is the 128 GB RAM upgrade (in progress); the free experiment is lowering it to 40960 (40 GiB). |

## Speed & serving

| Flag | Why |
|---|---|
| `--spec-type draft-mtp` | Speculative decoding using the model's own **MTP** (multi-token prediction) head as the drafter. Qwen3.8-27B was trained with an MTP module; the draft head proposes the next token(s), the full model verifies in one pass — more tokens per step, identical output (verification guarantees the same distribution), zero quality loss. The single biggest decode-speed win in this command. |
| `--spec-draft-n-max 2` | The draft head proposes at most 2 tokens per step. 2 is the sweet spot: more drafts means more wasted verification compute when the draft is wrong; the MTP module (trained with multiple steps) keeps 2 a reliable hit rate. |
| `--api-key <key>` | The llama-server OpenAI-compatible endpoint requires this Bearer key; Hermes is configured with the same one. In this repo: **placeholder only** — the real key lives in the systemd unit's `Environment=` line and is referenced via `${env.LLAMA_API_KEY}` (never in the config file, never in git). |
| `--jinja` | Use the chat template embedded in the GGUF (Jinja). Qwen3.8's message formatting — thinking mode, tool calls, system-message handling — is defined by that template; hand-rolling formatting breaks model behavior. Non-negotiable for Qwen models. |
| `--host 0.0.0.0 --port ${PORT}` | Listen on all interfaces (the Hermes containers reach the host via the Docker network / host gateway). `${PORT}` is substituted by llama-swap, which owns the stable port (`:9931`) and assigns the upstream port automatically. |

## Changing the hardware
Flags that scale with hardware: `-c`, `-np`, `--cache-ram`, `--tensor-split`, `-b`/`-ub`, `-ctk`/`-ctv`. Everything else is model/software policy and moves with you.
