#!/usr/bin/env bash
# Генератор нагрузки через шлюз. Нужны только bash и curl.
#   load_test.sh [параллельных клиентов] [секунд]
source "$(dirname "$0")/lib.sh"
workers="${1:-8}"; seconds="${2:-120}"; max_tokens="${MAX_TOKENS:-48}"
key="$(cat "$WORK/api-key-loadtest" 2>/dev/null)" || die "Нет ключа: сначала make up"
out="$(mktemp -d)"; trap 'rm -rf "$out"' EXIT
end=$((SECONDS + seconds))

worker() {
  local i=0
  while (( SECONDS < end )); do
    i=$((i + 1))
    # Разные промпты, чтобы prefix cache не делал всю работу за нас.
    curl -s -o /dev/null --max-time 120 -w '%{http_code} %{time_total}\n' \
      -H "x-api-key: $key" -H 'content-type: application/json' \
      -d "{\"model\":\"$MODEL_NAME\",\"max_tokens\":$max_tokens,\"messages\":[{\"role\":\"user\",\"content\":\"Request $1-$i. Write a short story about the number $((RANDOM % 1000)).\"}]}" \
      "$GATEWAY_URL/v1/chat/completions" >> "$out/$1" || true
  done
}

log "Нагрузка: $workers клиентов, $seconds с, до $max_tokens токенов в ответе"
for w in $(seq "$workers"); do worker "$w" & done
wait
cat "$out"/* | python3 -c '
import collections, sys
rows = [l.split() for l in sys.stdin if l.strip()]
codes = collections.Counter(r[0] for r in rows)
times = sorted(float(r[1]) for r in rows if r[0] == "200")
print(f"Запросов: {len(rows)}, коды: {dict(codes)}")
if times:
    q = lambda p: times[min(len(times) - 1, int(len(times) * p))]
    print(f"Полный ответ: p50 {q(.5):.1f} с, p95 {q(.95):.1f} с")'
