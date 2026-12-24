#!/usr/bin/env bash
# Один запрос к модели через шлюз от клиента demo.
#   chat.sh "What is Kubernetes?"
source "$(dirname "$0")/lib.sh"
body="$(python3 -c 'import json,sys; print(json.dumps({"model":sys.argv[1],"max_tokens":128,"messages":[{"role":"user","content":sys.argv[2]}]}))' \
  "$MODEL_NAME" "${1:-What is Kubernetes? Answer in one sentence.}")"
curl -sS --fail-with-body -H "x-api-key: $(cat "$WORK/api-key-demo")" -H 'content-type: application/json' \
  -d "$body" "$GATEWAY_URL/v1/chat/completions" \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["choices"][0]["message"]["content"]); print("\ntokens:", d["usage"]["prompt_tokens"], "+", d["usage"]["completion_tokens"])'
