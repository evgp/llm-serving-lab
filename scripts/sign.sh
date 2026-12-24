#!/usr/bin/env bash
# Подписывает образ локальной парой ключей cosign и тут же проверяет подпись.
#   sign.sh <образ@sha256:...>
source "$(dirname "$0")/lib.sh"
ref="${1:?нужна ссылка вида localhost:5001/имя@sha256:...}"
[[ "$ref" == *@sha256:* ]] || die "Подписываем только дайджест: тег можно перевесить на другой образ"

export COSIGN_PASSWORD="${COSIGN_PASSWORD:-lab-password}"
if [[ ! -f "$WORK/cosign.key" ]]; then
  log "Создаю пару ключей cosign в $WORK"
  cosign generate-key-pair --output-key-prefix "$WORK/cosign" >/dev/null 2>&1
fi
# Пустой signing-config: не отправлять запись о подписи в публичный журнал Rekor.
if [[ ! -f "$WORK/signing-config.json" ]]; then
  cosign signing-config create --out "$WORK/signing-config.json" >/dev/null
fi

cosign sign --yes --key "$WORK/cosign.key" --signing-config "$WORK/signing-config.json" "$ref" >/dev/null 2>"$WORK/cosign.log" \
  || { cat "$WORK/cosign.log" >&2; die "cosign не смог подписать $ref"; }
scripts/verify-signature.sh "$ref"
