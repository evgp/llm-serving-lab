#!/usr/bin/env bash
# Один запрос к модели через шлюз от клиента demo.
#   chat.sh "What is Kubernetes?"
source "$(dirname "$0")/lib.sh"
body="$(python3 -c 'import json,sys; print(json.dumps({"model":sys.argv[1],"max_tokens":128,"messages":[{"role":"user","content":sys.argv[2]}]}))' \
  "$MODEL_NAME" "${1:-What is Kubernetes? Answer in one sentence.}")"
answer="$(curl -sS --fail-with-body -H "x-api-key: $(cat "$WORK/api-key-demo")" -H 'content-type: application/json' \
  -d "$body" "$GATEWAY_URL/v1/chat/completions")" || die "Модель не ответила: ${answer:-шлюз недоступен}. Смотри make status"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(d["choices"][0]["message"]["content"]); print("\ntokens:", d["usage"]["prompt_tokens"], "+", d["usage"]["completion_tokens"])' "$answer"
