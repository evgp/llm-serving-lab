#!/usr/bin/env bash
# Роль «дата-инженеров»: кладёт готовую модель в handoff/<версия>/ вместе с SHA256SUMS.
# В жизни эта папка приезжает из MLflow, S3 или Azure ML, здесь мы качаем её с Hugging Face.
source "$(dirname "$0")/lib.sh"

version="${1:-v1.0.0}"
dest="handoff/$version"
base="https://huggingface.co/$MODEL_REPO/resolve/$MODEL_REVISION"
# Список файлов явный: ничего лишнего (например, pickle) из репозитория модели не приедет.
files=(LICENSE config.json generation_config.json merges.txt tokenizer.json tokenizer_config.json vocab.json model.safetensors)

mkdir -p "$dest"
for f in "${files[@]}"; do
  [[ -s "$dest/$f" ]] && continue
  log "Качаю $f"
  curl -fL --retry 3 -sS -o "$dest/$f.part" "$base/$f"
  mv "$dest/$f.part" "$dest/$f"
done

echo "$MODEL_SHA256  $dest/model.safetensors" | sha256_check \
  || die "SHA256 весов не совпал с закреплённым в lab.env. Удали $dest и скачай заново."
write_sums "$dest"
ok "Модель $MODEL_NAME $version лежит в $dest"
