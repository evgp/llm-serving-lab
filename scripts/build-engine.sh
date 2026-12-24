#!/usr/bin/env bash
# Готовит образ движка: кладёт в свой реестр и подписывает. Последняя строка: ссылка с дайджестом.
#   build-engine.sh          хороший движок
#   build-engine.sh slow     отвечает с задержкой 15 секунд
#   build-engine.sh broken   половина ответов 500
source "$(dirname "$0")/lib.sh"
variant="${1:-good}"
if [[ "$ENGINE" == vllm ]]; then version="$VLLM_VERSION"; else version="$LLAMACPP_VERSION"; fi
good="$REGISTRY/engine-$ENGINE:$version"

if [[ "$variant" == good ]]; then
  if [[ "$ENGINE" == vllm ]]; then
    # Официальный образ не меняем, а копируем к себе: так релиз не зависит от Docker Hub.
    log "Качаю vllm/vllm-openai-cpu:$VLLM_VERSION (около 2 ГБ)"
    docker pull --quiet "vllm/vllm-openai-cpu:$VLLM_VERSION" >/dev/null
    # Через docker build, чтобы в реестр попала одна платформа, а не весь набор.
    echo "FROM vllm/vllm-openai-cpu:$VLLM_VERSION" > "$WORK/Dockerfile.engine"
    publish "$good" -f "$WORK/Dockerfile.engine" images/chaos
  else
    publish "$good" --build-arg "LLAMACPP_VERSION=$LLAMACPP_VERSION" images/engine-llamacpp
  fi
  exit 0
fi

case "$variant" in
  slow)   args=(--build-arg CHAOS_DELAY_SECONDS=15) ;;
  broken) args=(--build-arg CHAOS_ERROR_RATE=0.5) ;;
  *) die "Вариант должен быть good, slow или broken" ;;
esac
publish "$good-$variant" -f "images/chaos/Dockerfile.$ENGINE" --build-arg "ENGINE_IMAGE=$good" "${args[@]}" images/chaos
