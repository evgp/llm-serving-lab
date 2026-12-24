#!/usr/bin/env bash
# Проверяет NetworkPolicy делом, а не по наличию манифеста: политика без поддержки
# в сетевом плагине или ядре молча ничего не блокирует.
source "$(dirname "$0")/lib.sh"
fail=0
pod="$(K -n llm get pod -l app=llm --field-selector status.phase=Running -o jsonpath='{.items[*].metadata.name}' | cut -d' ' -f1)"
[[ -n "$pod" ]] || die "Нет запущенного пода модели, смотри make status"
ip="$(K -n llm get pod "$pod" -o jsonpath='{.status.podIP}')"

log "Вход: чужой под стучится в модель напрямую, мимо шлюза"
K -n default delete pod netcheck --ignore-not-found >/dev/null
if K -n default run netcheck --image=busybox:1.37 --restart=Never --attach --rm --quiet --pod-running-timeout=2m \
  -- wget -q -T 5 -O /dev/null "http://$ip:8000/health" >/dev/null 2>&1; then
  warn "НЕ заблокировано"; fail=1
else ok "Заблокировано"; fi

log "Выход: под модели идёт к Argo CD внутри кластера"
target="$(K -n argocd get svc argocd-server -o jsonpath='{.spec.clusterIP}')"
if K -n llm exec "$pod" -c engine -- curl -s -o /dev/null --max-time 5 "http://$target"; then
  warn "НЕ заблокировано"; fail=1
else ok "Заблокировано"; fi

log "Через шлюз с ключом модель доступна"
curl -fsS -o /dev/null -H "x-api-key: $(cat "$WORK/api-key-loadtest")" "$GATEWAY_URL/v1/models" || die "Шлюз не отвечает, смотри make status"
ok "Доступна"

if (( fail )); then
  die "Сетевой плагин не применяет политики. Причина обычно в ядре без модуля nft_queue:
    kubectl -n kube-system logs ds/kindnet | grep -i nftables
    sudo modprobe nft_queue && kubectl -n kube-system rollout restart ds/kindnet"
fi
