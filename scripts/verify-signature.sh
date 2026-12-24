#!/usr/bin/env bash
# Проверяет подпись образа публичным ключом лабы. Код возврата не 0, если подписи нет.
#   verify-signature.sh <образ@sha256:...>
source "$(dirname "$0")/lib.sh"
ref="${1:?нужна ссылка на образ}"
# insecure-ignore-tlog: записи в публичном журнале нет намеренно, доверие держится на ключе.
cosign verify --key "$WORK/cosign.pub" --insecure-ignore-tlog=true "$ref" >/dev/null 2>"$WORK/cosign.log" \
  || { tail -3 "$WORK/cosign.log" >&2; die "Подпись НЕ прошла проверку: $ref"; }
ok "Подпись верна: $ref"
