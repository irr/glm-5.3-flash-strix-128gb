# GLM-5.3-Flash on Strix Halo (128 GB)

[![License: MITNC-1.0](https://img.shields.io/badge/License-MITNC--1.0-blue.svg)](LICENSE)

One script, `run.sh`, that clones ROCmFPX, builds it, downloads the model and starts an OpenAI-compatible server for
[GLM-5.3-Flash](https://huggingface.co/zai-org/GLM-5.3-Flash) on an AMD Ryzen AI Max ("Strix Halo", gfx1151) machine with 128 GB of memory. The whole model runs on the GPU.

- **Model:** [`cafonez/GLM-5.3-Flash-Strix-128GB-GGUF`](https://huggingface.co/cafonez/GLM-5.3-Flash-Strix-128GB-GGUF): 3.00 bpw GGUF (IQ2_S / IQ3_XXS experts), 112 GiB in 3 shards. GLM-5.3-Flash is a 320.8B-parameter MoE (288 experts, top-8, 18B active).
- **Engine:** the [`glm-5.3-flash-strix128`](https://github.com/charlie12345/ROCmFPX/tree/glm-5.3-flash-strix128) branch of ROCmFPX (a llama.cpp fork), which has HIP kernels tuned for this model on gfx1151.

## Requirements

- AMD Ryzen AI Max (Radeon 8060S/8065S, gfx1151) with 128 GB of RAM
- Linux with ROCm (HIP) installed. ROCm 7.1 (Ubuntu packages) and ROCm 10.2 (TheRock) have both been tested with this model.
- `git`, `cmake`, a C++ toolchain
- [`uv`](https://docs.astral.sh/uv/). The script uses `uvx hf` to download the model.
- About 115 GiB of free disk space for the model, plus room for the build
- A headless machine or a very light desktop. The model leaves only a few GiB of memory for everything else.

## Recipe

### 1. Let the GPU use the memory (one-time)

Strix Halo's GPU uses system memory through GTT. Set the BIOS GPU carve-out (UMA frame buffer) to its minimum, then raise the GTT limit to 120 GiB with kernel parameters:

```
ttm.pages_limit=31457280 ttm.page_pool_size=31457280
```

On Ubuntu, add them to `GRUB_CMDLINE_LINUX_DEFAULT` in `/etc/default/grub`, then:

```bash
sudo update-grub
sudo reboot
```

Check the result after the reboot (it should show about 120 GiB, in bytes):

```bash
cat /sys/class/drm/card*/device/mem_info_gtt_total
```

### 2. Run it

```bash
./run.sh
```

You don't need to clone ROCmFPX yourself. Everything lives next to `run.sh`, and the script works from any current directory:

```
glm-5.3-flash-strix-128gb/
├── run.sh
├── ROCmFPX/                          # cloned by run.sh; llama-server is built in ROCmFPX/build
└── GLM-5.3-Flash-Strix-128GB-GGUF/   # model shards, downloaded by run.sh
```

The first run clones ROCmFPX, builds `llama-server` and downloads the model (~112 GiB), so it takes a while. Later runs update the clone, rebuild the server and reuse the downloaded model.

When you see the server listening, it's ready at `http://<machine-ip>:8000/v1`.

## What `run.sh` does

1. **Gets the code:** if `./ROCmFPX` doesn't exist, clones the `glm-5.3-flash-strix128` branch of ROCmFPX there. Otherwise it runs `git fetch origin`, checks out the branch, and runs `git pull --ff-only` in that folder. If the pull fails, the script keeps going with the local code.
2. **Builds the server:** deletes `ROCmFPX/build/` and does a clean Release build of `llama-server` only, with HIP for `gfx1151` and `GGML_HIP_NO_VMM=ON`.
3. **Downloads the model if needed:** if `./GLM-5.3-Flash-Strix-128GB-GGUF/GLM-5.3-Flash-Strix128-IQ2S-IQ3XXS-00001-of-00003.gguf` is missing, it runs `uvx hf download cafonez/GLM-5.3-Flash-Strix-128GB-GGUF` into that folder.
4. **Starts the server:** replaces itself (`exec`) with `llama-server`, with every layer on the GPU and the settings below.

## Configuration

Set these environment variables to change the defaults:

| variable | default | meaning |
|---|---|---|
| `PORT` | `8000` | port to listen on |
| `HOST` | `0.0.0.0` | address to bind (all interfaces) |
| `CTX` | `131072` | context size in tokens (128K) |
| `UB` | `512` | physical batch size (`-ub`) |
| `BRANCH` | `glm-5.3-flash-strix128` | ROCmFPX branch to clone and build |
| `SRC_DIR` | `./ROCmFPX` | where ROCmFPX is cloned and built |
| `MODEL_DIR` | `./GLM-5.3-Flash-Strix-128GB-GGUF` | where the model shards are stored |

Default paths are relative to the folder that contains `run.sh`.

Examples:

```bash
HOST=127.0.0.1 PORT=8080 ./run.sh   # local only, on port 8080
CTX=65536 UB=2048 ./run.sh          # 64K context, faster prompt processing
```

Memory: on a 128 GB machine, both 128K context with `-ub 512` and 64K context with `-ub 2048` fit. Larger `UB` values add compute buffers, so keep `UB` between 512 and 2048.

### Server settings used

| flag | meaning |
|---|---|
| `ROCMFPX_DRAFT_VOCAB=16384` | ROCmFPX setting: draft steps score only the 16384 most likely tokens. It only has an effect when MTP drafting is enabled, which `run.sh` does not do. |
| `-dev ROCm0 -ngl 999` | use the GPU and put every layer on it |
| `-fa on` | flash attention |
| `-c $CTX` | context size |
| `-b 2048 -ub $UB` | logical / physical batch size |
| `-ctk q8_0 -ctv q8_0` | 8-bit KV cache |
| `-np 1` | one request slot (one conversation at a time) |
| `--jinja` | use the model's chat template (needed for thinking and tool calls) |
| `--temp 0.7 --top-p 0.95` | default sampling |
| `--host $HOST --port $PORT` | listen address |
| `--metrics` | Prometheus metrics at `/metrics` |
| `--alias GLM-5.3-Flash-Strix128-IQ2S-IQ3XXS` | model id in API responses (default would be the model file path) |

## Using the server

Any OpenAI-compatible client works with base URL `http://<host>:8000/v1`. Use `GLM-5.3-Flash-Strix128-IQ2S-IQ3XXS` as the model id.

```bash
curl http://localhost:8000/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "messages": [{"role": "user", "content": "Write a haiku about unified memory."}]
  }'
```

Thinking is on by default. To turn it off for a request, add:

```json
"chat_template_kwargs": {"enable_thinking": false}
```

Health and metrics:

```bash
curl http://localhost:8000/health
curl http://localhost:8000/metrics
```

## Notes

- **Network exposure:** the default `HOST=0.0.0.0` makes the server reachable from your whole network, with no authentication. Use `HOST=127.0.0.1` if you only need it on this machine.
- **Every run rebuilds:** the script deletes `ROCmFPX/build/` each time, so each start includes a full build of `llama-server`.
- **The clone must be clean:** the script runs `git checkout` in `ROCmFPX/`, so local changes there that conflict with the branch will stop it.
- **Model location:** the model is stored in `GLM-5.3-Flash-Strix-128GB-GGUF/` next to `run.sh`, outside the ROCmFPX clone. To reuse an existing download, put (or symlink) that folder there, or point `MODEL_DIR` at it.
- **Existing ROCmFPX checkout:** to build from a clone you already have, point `SRC_DIR` at it.

## Credits and license

- Model: [Z.ai GLM-5.3-Flash](https://huggingface.co/zai-org/GLM-5.3-Flash), MIT License.
- GGUF quantization: [cafonez/GLM-5.3-Flash-Strix-128GB-GGUF](https://huggingface.co/cafonez/GLM-5.3-Flash-Strix-128GB-GGUF).
- Engine: [ROCmFPX](https://github.com/charlie12345/ROCmFPX/tree/glm-5.3-flash-strix128), based on [llama.cpp](https://github.com/ggml-org/llama.cpp).

## License

Released under the **MIT + NO CLAUDE License (`MITNC-1.0`, `LicenseRef-MITNC-1.0`)** — see [`LICENSE`](LICENSE). Permissive MIT-style rights (use, copy, modify, merge, publish, distribute, sublicense, and/or sell, including commercial and research use) are granted to everyone except Excluded Parties as defined in Section 2 of [`LICENSE`](LICENSE).
