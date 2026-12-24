#!/usr/bin/env bash
# Показывает, что CI не пропускает плохие поставки. Каждая проверка обязана упасть.
source "$(dirname "$0")/lib.sh"
expect_reject() {
  local what="$1"; shift
  if "$@"; then die "$what прошёл проверку, а не должен был"; else ok "$what отклонён, как и положено"; fi
}
log "Прислали pickle вместо safetensors"
scripts/make-release.sh v0.0.1-pickle pickle; expect_reject "pickle" scripts/verify-weights.sh handoff/v0.0.1-pickle
log "Файл весов изменили после подсчёта сумм"
scripts/make-release.sh v0.0.2-tampered tampered; expect_reject "подменённый файл" scripts/verify-weights.sh handoff/v0.0.2-tampered
log "Образ без подписи"
echo "FROM scratch
LABEL unsigned=$RANDOM" > "$WORK/Dockerfile.unsigned"
docker build -q --provenance=false -t "$REGISTRY/unsigned:demo" -f "$WORK/Dockerfile.unsigned" images/chaos >/dev/null
docker push -q "$REGISTRY/unsigned:demo" >/dev/null
expect_reject "неподписанный образ" scripts/verify-signature.sh "$REGISTRY/unsigned@$(digest_of "$REGISTRY/unsigned:demo")"
log "Модель с испорченными весами: форматы и суммы в порядке, ответы нет"
scripts/make-release.sh v0.0.3-garbled garbled
scripts/verify-weights.sh handoff/v0.0.3-garbled
expect_reject "бессмысленная модель" scripts/eval-local.sh v0.0.3-garbled
rm -rf handoff/v0.0.1-pickle handoff/v0.0.2-tampered handoff/v0.0.3-garbled
