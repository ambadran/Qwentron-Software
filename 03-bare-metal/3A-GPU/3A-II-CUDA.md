# CUDA toolkit

## 🎯 Profile note
⚠ **CUDA 13.1** is the only version that worked on this stack (real-world testing). Other GPU/driver combinations may need a different version — check driver↔CUDA compatibility for your setup; do not copy this version blindly.

## Install (runfile)
1. NVIDIA CUDA download page → **Linux / x86_64 / Ubuntu / 24.04 / Runfile** → download the `.run` file.
2. ```bash
   sudo sh <the downloaded .run file>
   ```
3. Interactive steps — two things that matter:
   - First prompt: press **Continue** (not Abort).
   - Component selection: **uncheck "NVIDIA driver"** — and everything except the CUDA toolkit/libraries.
   - Why: the runfile bundles a driver installer. Leaving it on can reinstall a different driver than the only one that works on this rig (`580-open`) — and break everything.

## Shell profile
Add to `~/.bash_aliases`:
```bash
export PATH=/usr/local/cuda-13.1/bin${PATH:+:${PATH}}
```
⚠ Optional addition (not in the original notes; my flag): if you ever hand-compile CUDA programs you will also typically want the library directory:
```bash
export LIBRARY_PATH=/usr/local/cuda-13.1/lib64${LIBRARY_PATH:+:${LIBRARY_PATH}}
```
(The llama.cpp build below works with PATH alone — CMake finds the toolkit.)

## Verify
```bash
nvcc --version        # 13.1
nvidia-smi            # both GPUs still present
```
