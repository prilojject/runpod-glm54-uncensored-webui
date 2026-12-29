#!/usr/bin/env bash
# Starts llama-server (OpenAI-compatible API, port 8000) and Open WebUI (port 8080).
# Everything persistent lives under /workspace (models, chats, logs).
set -uo pipefail

MODEL_REPO="${MODEL_REPO:-AtomicChat/GLM-5.4-Uncensored-GSQ-RCO-GGUF}"
MODEL_REVISION="${MODEL_REVISION:-main}"
# Build name inside the repo. Shards are at the repo root:
#   GLM-5.4-Uncensored-GSQ-RCO-<BUILD>-00001-of-0000N.gguf ...
# Builds: IQ1_M (5 shards, 185.00 GB, default), IQ2_XXS (6 shards, 211.42 GB).
MODEL_BUILD="${MODEL_BUILD:-IQ1_M}"
MODEL_PREFIX="GLM-5.4-Uncensored-GSQ-RCO-${MODEL_BUILD}"
# MODEL_INCLUDE overrides the shard glob (root-level files only).
MODEL_INCLUDE="${MODEL_INCLUDE:-${MODEL_PREFIX}-*-of-*.gguf}"
[ -n "${MODEL_FILE:-}" ] && MODEL_INCLUDE="$MODEL_FILE"
case "$MODEL_BUILD" in IQ2_XXS) DEFAULT_SHARDS=6 ;; *) DEFAULT_SHARDS=5 ;; esac
EXPECTED_SHARDS="${EXPECTED_SHARDS:-$DEFAULT_SHARDS}"
MODEL_ALIAS="${MODEL_ALIAS:-glm-5.4-uncensored}"
CTX_SIZE="${CTX_SIZE:-32768}"
PARALLEL="${PARALLEL:-1}"
GPU_LAYERS="${GPU_LAYERS:-999}"
CACHE_TYPE_K="${CACHE_TYPE_K:-q8_0}"
CACHE_TYPE_V="${CACHE_TYPE_V:-q8_0}"
LLAMA_PORT="${LLAMA_PORT:-8000}"
WEBUI_PORT="${WEBUI_PORT:-8080}"
LLAMA_API_KEY="${LLAMA_API_KEY:-}"
# Recommended sampling stored in the GGUF: temperature 1.0, top_p 0.95.
SAMPLING_ARGS="${SAMPLING_ARGS:---temp 1.0 --top-p 0.95}"
# Reasoning effort passed to the embedded GLM-5.4 template: low | high | max (template default max).
# low keeps chat replies fast. Set to "default" to keep the template default.
REASONING_EFFORT="${REASONING_EFFORT-low}"
# Optional external chat template file; empty = template embedded in the GGUF.
CHAT_TEMPLATE_FILE="${CHAT_TEMPLATE_FILE:-}"
LLAMA_EXTRA_ARGS="${LLAMA_EXTRA_ARGS:-}"
WS="${WORKSPACE_DIR:-/workspace}"
MODEL_DIR="${MODEL_DIR:-$WS/models/${MODEL_REPO//\//__}/$MODEL_REVISION}"
LOG_DIR="$WS/logs"
mkdir -p "$MODEL_DIR" "$LOG_DIR" "$WS/open-webui" "$WS/.cache"
STATUS="$LOG_DIR/status.txt"
status() { echo "$(date -u '+%F %T UTC') $*" | tee -a "$STATUS"; }

# --- optional SSH (RunPod injects PUBLIC_KEY) ---
if [ -n "${PUBLIC_KEY:-}" ]; then
  mkdir -p ~/.ssh && chmod 700 ~/.ssh && echo "$PUBLIC_KEY" >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys
  ssh-keygen -A >/dev/null 2>&1; /usr/sbin/sshd || true
fi

nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader 2>/dev/null | tee -a "$STATUS"
free -g 2>/dev/null | awk '/Mem:/{print "system RAM: " $2 " GB total, " $7 " GB available"}' | tee -a "$STATUS"
df -h "$WS" 2>/dev/null | awk 'NR==2{print "workspace disk: " $2 " size, " $4 " free"}' | tee -a "$STATUS"

# --- Open WebUI starts right away (model shows up when llama-server is ready) ---
export HF_HOME="$WS/.cache/huggingface"
export DATA_DIR="$WS/open-webui"
if [ ! -f "$DATA_DIR/.secret_key" ]; then head -c 32 /dev/urandom | base64 > "$DATA_DIR/.secret_key"; fi
export WEBUI_SECRET_KEY="${WEBUI_SECRET_KEY:-$(cat "$DATA_DIR/.secret_key")}"
export OPENAI_API_BASE_URL="http://127.0.0.1:$LLAMA_PORT/v1"
export OPENAI_API_KEY="${LLAMA_API_KEY:-none}"
export ENABLE_OLLAMA_API="${ENABLE_OLLAMA_API:-False}"
export DEFAULT_MODELS="${DEFAULT_MODELS:-$MODEL_ALIAS}"
export WEBUI_NAME="${WEBUI_NAME:-GLM-5.4 Uncensored Chat}"
export ANONYMIZED_TELEMETRY=False DO_NOT_TRACK=True SCARF_NO_ANALYTICS=True
( cd "$DATA_DIR" && exec open-webui serve --host 0.0.0.0 --port "$WEBUI_PORT" ) >> "$LOG_DIR/open-webui.log" 2>&1 &
status "open-webui starting on :$WEBUI_PORT"

# --- download the shards of one build (resumable, skipped when already present) ---
export HF_XET_HIGH_PERFORMANCE=1
# Root-level shards only (maxdepth 1).
list_shards() { find "$MODEL_DIR" -maxdepth 1 -type f -name "$MODEL_INCLUDE" ! -name '*.incomplete' 2>/dev/null | sort; }
shard_count() { list_shards | grep -c . ; }
dl() {
  local t0=$(date +%s)
  status "downloading $MODEL_REPO@$MODEL_REVISION ($MODEL_INCLUDE) -> $MODEL_DIR"
  ( while sleep 60; do status "download progress: $(du -sh "$MODEL_DIR" 2>/dev/null | cut -f1) on disk"; done ) & local mon=$!
  for i in 1 2 3 4 5 6 7 8; do
    if hf download "$MODEL_REPO" --revision "$MODEL_REVISION" --local-dir "$MODEL_DIR" --include "$MODEL_INCLUDE" >> "$LOG_DIR/download.log" 2>&1 \
       && [ "$(shard_count)" -ge "$EXPECTED_SHARDS" ]; then break; fi
    status "download attempt $i incomplete ($(shard_count)/$EXPECTED_SHARDS shards; tail: $(tail -c 300 "$LOG_DIR/download.log" | tr '\n' ' ')), retrying in 15s"; sleep 15
  done
  kill $mon 2>/dev/null
  status "download step done in $(( $(date +%s) - t0 ))s, $(du -sh "$MODEL_DIR" | cut -f1) on disk"
}
if [ "$(shard_count)" -ge "$EXPECTED_SHARDS" ]; then
  status "all $EXPECTED_SHARDS shards already present in $MODEL_DIR"
else
  dl
fi

N=$(shard_count)
MAIN=$(list_shards | grep -- '-00001-of-' | head -1)
if [ "$N" -lt "$EXPECTED_SHARDS" ] || [ -z "$MAIN" ]; then
  status "ERROR: expected $EXPECTED_SHARDS shards matching $MODEL_INCLUDE, found $N (first shard: ${MAIN:-missing}). Not starting llama-server."
  list_shards | tee -a "$STATUS"
  sleep infinity
fi
status "model: $MAIN ($N/$EXPECTED_SHARDS shards, $(du -sh "$MODEL_DIR" | cut -f1) on disk)"
list_shards | while read -r f; do status "  shard $(basename "$f") $(stat -c %s "$f") bytes"; done

ARGS=(-m "$MAIN" --host 0.0.0.0 --port "$LLAMA_PORT" --alias "$MODEL_ALIAS"
      -c $(( CTX_SIZE * PARALLEL )) -np "$PARALLEL" -ngl "$GPU_LAYERS" -fa on --jinja --metrics
      -ctk "$CACHE_TYPE_K" -ctv "$CACHE_TYPE_V")
[ -n "$CHAT_TEMPLATE_FILE" ] && [ -f "$CHAT_TEMPLATE_FILE" ] && ARGS+=(--chat-template-file "$CHAT_TEMPLATE_FILE")
[ -n "$REASONING_EFFORT" ] && [ "$REASONING_EFFORT" != "default" ] && ARGS+=(--reasoning-effort "$REASONING_EFFORT")
[ -n "$LLAMA_API_KEY" ] && ARGS+=(--api-key "$LLAMA_API_KEY")
# shellcheck disable=SC2206
ARGS+=($SAMPLING_ARGS $LLAMA_EXTRA_ARGS)

status "starting llama-server on :$LLAMA_PORT ctx/slot=$CTX_SIZE slots=$PARALLEL ngl=$GPU_LAYERS kv=$CACHE_TYPE_K/$CACHE_TYPE_V effort=${REASONING_EFFORT:-default}"
while true; do
  /app/llama-server "${ARGS[@]}" >> "$LOG_DIR/llama-server.log" 2>&1
  status "llama-server exited with code $?, restarting in 10s (see $LOG_DIR/llama-server.log)"
  sleep 10
done
