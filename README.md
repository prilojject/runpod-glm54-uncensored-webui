# GLM-5.4 Uncensored — llama.cpp + Open WebUI (RunPod Pod template)

Zero-config private chat with the uncensored GLM-5.4: deploy the template, wait for the model shards to download, open the chat. Nothing to configure, no Hugging Face token needed.

## What you get

- **A private chat in the browser.** Open WebUI is pre-wired to GLM-5.4 Uncensored; sign up (the first account becomes admin) and start chatting.
- **An OpenAI-compatible API** on port 8000 (`/v1/chat/completions`).
- **32k context** per slot, all layers on the GPUs (`-ngl 999`, split automatically across every GPU in the pod), KV cache `q8_0`, flash attention.
- **Model:** [AtomicChat/GLM-5.4-Uncensored-GSQ-RCO-GGUF](https://huggingface.co/AtomicChat/GLM-5.4-Uncensored-GSQ-RCO-GGUF), build `IQ1_M`, 5 shards `GLM-5.4-Uncensored-GSQ-RCO-IQ1_M-00001-of-00005.gguf` … `-00005-of-00005.gguf` (185.00 GB). Base model [zai-org/GLM-5.4](https://huggingface.co/zai-org/GLM-5.4-BF16) (GLM-5.4 license). The uncensored edit is already merged into the weights. Architecture `glm-loop` (GLM-5.4 loop transformer).
- **Inference:** [llama.cpp](https://github.com/ggml-org/llama.cpp) `llama-server` b13728 (CUDA, supports architecture `glm-loop`, added by PR #35707), `--jinja` with the chat template embedded in the GGUF.
- **UI:** [Open WebUI](https://github.com/open-webui/open-webui) 0.14, pre-wired to the local model.
- **Image:** `ghcr.io/prilojject/runpod-glm54-uncensored-webui:latest` (built by GitHub Actions from this repo).

## Environment variables

| Variable | Default | Meaning |
|---|---|---|
| `MODEL_REPO` | `AtomicChat/GLM-5.4-Uncensored-GSQ-RCO-GGUF` | Hugging Face GGUF repo |
| `MODEL_REVISION` | `main` | Branch / tag / commit |
| `MODEL_BUILD` | `IQ1_M` | Build to download: `IQ1_M` (5 shards, 185.00 GB) or `IQ2_XXS` (6 shards, 211.42 GB; needs more VRAM and a larger volume) |
| `MODEL_INCLUDE` | `GLM-5.4-Uncensored-GSQ-RCO-<MODEL_BUILD>-*-of-*.gguf` | Glob of the shard files (root of the repo only) |
| `EXPECTED_SHARDS` | `5` (`6` for `IQ2_XXS`) | llama-server starts only when this many shards are present |
| `CTX_SIZE` | `32768` | Context per chat slot |
| `PARALLEL` | `1` | Concurrent requests (slots) |
| `GPU_LAYERS` | `999` | Layers offloaded to the GPUs (`-ngl`) |
| `CACHE_TYPE_K` / `CACHE_TYPE_V` | `q8_0` / `q8_0` | KV cache type |
| `REASONING_EFFORT` | `low` | `low`, `high` or `max` (the embedded template defaults to `max`, slower). `default` keeps the template default. Override per request with `reasoning_effort` |
| `SAMPLING_ARGS` | `--temp 1.0 --top-p 0.95` | Default sampling (from the GGUF metadata) |
| `CHAT_TEMPLATE_FILE` | empty | Optional external chat template; empty = template embedded in the GGUF |
| `LLAMA_API_KEY` | empty | Bearer key for port 8000 (Open WebUI is wired automatically) |
| `LLAMA_EXTRA_ARGS` | empty | Extra `llama-server` flags |
| `HF_TOKEN` | empty | Only needed for gated/private repos |

Progress and logs: `/workspace/logs/status.txt`, `download.log`, `llama-server.log`, `open-webui.log` (web terminal or SSH).

License: MIT (this repo). Model and software keep their own licenses (model: GLM-5.4 license).

Source and issues: https://github.com/prilojject/runpod-glm54-uncensored-webui
