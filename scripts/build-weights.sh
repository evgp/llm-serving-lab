#!/usr/bin/env bash
# Пакует проверенную модель в OCI-образ, отправляет в реестр и подписывает.
# Последняя строка вывода: ссылка с дайджестом.
#   build-weights.sh v1.0.0
source "$(dirname "$0")/lib.sh"
version="${1:?нужна версия, например v1.0.0}"
src="handoff/$version"
scripts/verify-weights.sh "$src"

if [[ "$ENGINE" == vllm ]]; then
  ref="$(publish "$REGISTRY/weights:$version" -f images/weights/Dockerfile "$src" | tail -1)"
else
  scripts/convert-gguf.sh "$version"
  ref="$(publish "$REGISTRY/weights:$version-gguf" -f images/weights/Dockerfile.gguf "$WORK/gguf/$version" | tail -1)"
fi

if [[ "$WEIGHTS_MODE" == initcopy ]]; then
  suffix=""; if [[ "$ENGINE" == llamacpp ]]; then suffix="-gguf"; fi
  ref="$(publish "$REGISTRY/weights-init:$version$suffix" --build-arg "WEIGHTS_IMAGE=$ref" images/weights-init | tail -1)"
fi
echo "$ref"
