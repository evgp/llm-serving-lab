#!/usr/bin/env bash
# safetensors -> GGUF (Q8) для llama.cpp. Результат в .work/gguf/<версия>/.
source "$(dirname "$0")/lib.sh"
version="${1:?нужна версия}"
src="handoff/$version"; out="$WORK/gguf/$version"
# Повторно не конвертируем, если исходные файлы те же.
if [[ -f "$out/model.gguf" ]] && cmp -s "$src/SHA256SUMS" "$out/SOURCE_SHA256SUMS"; then exit 0; fi

rm -rf "$out"; mkdir -p "$out"
log "Собираю конвертер GGUF (первый раз несколько минут)"
# TORCH_INDEX можно указать свой, если download.pytorch.org закрыт корпоративным прокси.
docker build -q --build-arg "LLAMACPP_VERSION=$LLAMACPP_VERSION" ${TORCH_INDEX:+--build-arg "TORCH_INDEX=$TORCH_INDEX"} -t llm-lab/gguf-converter images/gguf-converter >/dev/null
log "Конвертирую $version в GGUF Q8"
docker run --rm --network none --user "$(id -u):$(id -g)" \
  -v "$PWD/$src:/in:ro" -v "$PWD/$out:/out" llm-lab/gguf-converter \
  /in --outfile /out/model.gguf --outtype q8_0 >"$WORK/gguf.log" 2>&1 \
  || { tail -5 "$WORK/gguf.log" >&2; die "Конвертация не удалась, лог в $WORK/gguf.log"; }
cp "$src/LICENSE" "$out/"
write_sums "$out"
cp "$src/SHA256SUMS" "$out/SOURCE_SHA256SUMS"
