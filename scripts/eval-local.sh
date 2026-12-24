#!/usr/bin/env bash
# Поднимает движок в Docker с проверяемыми весами и гоняет золотой набор.
#   eval-local.sh v1.1.0
source "$(dirname "$0")/lib.sh"
version="${1:?нужна версия}"
name="llm-lab-eval"; port="${EVAL_PORT:-18000}"
trap 'docker rm -f "$name" >/dev/null 2>&1 || true' EXIT
docker rm -f "$name" >/dev/null 2>&1 || true

if [[ "$ENGINE" == vllm ]]; then
  models="$PWD/handoff/$version"; image="vllm/vllm-openai-cpu:$VLLM_VERSION"
  args=(--model=/models "--served-model-name=$MODEL_NAME" --dtype=bfloat16 --max-model-len=2048
        --max-num-seqs=1 --kv-cache-memory-bytes=100663296 --enforce-eager)
else
  scripts/convert-gguf.sh "$version"
  models="$PWD/$WORK/gguf/$version"; image="$REGISTRY/engine-llamacpp:$LLAMACPP_VERSION"
  args=(--model /models/model.gguf --alias "$MODEL_NAME" --host 0.0.0.0 --port 8000 --ctx-size 2048 --parallel 1)
fi

log "Запускаю $ENGINE с весами $version для проверки"
docker run -d --name "$name" -p "127.0.0.1:$port:8000" --shm-size 512m -e HF_HUB_OFFLINE=1 \
  -v "$models:/models:ro" "$image" "${args[@]}" >/dev/null
for _ in $(seq 100); do
  curl -sf "http://localhost:$port/health" >/dev/null && break
  if [[ "$(docker inspect -f '{{.State.Running}}' "$name")" != true ]]; then
    docker logs --tail 15 "$name" >&2; die "Движок не запустился с этими весами"
  fi
  sleep 3
done
python3 eval/eval.py --url "http://localhost:$port" --model "$MODEL_NAME" >&2 || die "Eval не пройден: $version в прод не идёт"
ok "Eval пройден: $version"
