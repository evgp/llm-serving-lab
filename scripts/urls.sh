#!/usr/bin/env bash
# Адреса и пароли лабы.
source "$(dirname "$0")/lib.sh"
argocd_password="$(K -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | python3 -c 'import base64,sys; print(base64.b64decode(sys.stdin.read()).decode())')"
cat <<X

  Модель      $GATEWAY_URL/v1/chat/completions   ключ: $WORK/api-key-demo
  Grafana     http://localhost:13000/d/llm-serving   admin / lab-password
  Prometheus  $PROMETHEUS_URL
  Argo CD     http://localhost:18081   admin / $argocd_password
  Git (Gitea) http://localhost:$GIT_PORT/$GIT_USER/llm-gitops   $GIT_USER / $GIT_PASSWORD

  Проверка:   make chat
X
