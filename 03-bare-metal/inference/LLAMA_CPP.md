# llama.cpp (source build)

**Why a source build:** the flag set we run (MTP speculative decoding, unified KV, host-RAM prompt cache, context checkpoints) requires a recent `master` — distro packages lag.

## 1. Build dependencies
```bash
sudo apt install -y git build-essential cmake ccache
sudo apt install -y libssl-dev libnccl-dev libnccl2
```
⚠ Note: the original builder's notes list `libssl-dev`, `libnccl2`, `libnccl-dev` as needed but do not record how they were installed — the plain `apt install` above is the assumed method (on Ubuntu 24.04 the nccl packages live in the `universe` repo). Confirm on a fresh install.

## 2. Get the source
```bash
git clone https://github.com/ggml-org/llama.cpp
cd llama.cpp
```
🎯 Profile: the original rig builds from a nested local copy at `~/llama.cpp/llama.cpp-cuda/llama.cpp2` — the build commands are identical, only the path differs. The llama-swap template uses a `<LLAMA_SERVER_BIN>` placeholder for this.

## 3. Configure
```bash
cmake -B build-cuda \
  -DCMAKE_BUILD_TYPE=Release \
  -DGGML_CUDA=ON \
  -DGGML_NATIVE=ON \
  -DGGML_LTO=ON
```
Flag by flag:

| Flag | Meaning |
|---|---|
| `-B build-cuda` | Build directory (keeps the source tree clean; named for the target). |
| `-DCMAKE_BUILD_TYPE=Release` | **The most important flag** — release optimizations, no debug instrumentation. A build without it is dramatically slower. ⚠ Correction: the original notes say `-DCMAKE_BUILD=Release` — that is **not a real CMake variable** (silent no-op → unoptimized build). The correct variable is `CMAKE_BUILD_TYPE`. |
| `-DGGML_CUDA=ON` | Build the CUDA backend for NVIDIA GPUs. |
| `-DGGML_NATIVE=ON` | Tune CPU code to the host CPU (architecture-specific intrinsics). |
| `-DGGML_LTO=ON` | Link-time optimization — a bit more compile time, a faster binary. |

## 4. Build
```bash
cmake --build build-cuda --config Release -j $(nproc)
```
- `$(nproc)` = your CPU core count (the original notes used `-j 8` — substitute your own).
- `--config Release` is a no-op for the default Makefiles generator but harmless (it exists for multi-config generators).
- The first build takes a while; `ccache` makes rebuilds fast.

## 5. Verify
```bash
build-cuda/bin/llama-server --version
```
This binary is what the llama-swap service runs (next doc).
