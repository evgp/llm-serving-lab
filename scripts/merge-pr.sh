#!/usr/bin/env bash
# Сливает PR в Gitea. С этого момента новую версию начинает выкатывать Argo CD.
source "$(dirname "$0")/lib.sh"
number="${1:?нужен номер PR}"
for _ in $(seq 15); do   # сразу после открытия Gitea ещё считает конфликты
  if curl -fsS -o /dev/null -u "$GIT_USER:$GIT_PASSWORD" -H 'content-type: application/json' \
    -d '{"Do":"squash","delete_branch_after_merge":true}' \
    "$GIT_API/repos/$GIT_USER/llm-gitops/pulls/$number/merge" 2>/dev/null; then
    ok "PR $number слит, Argo CD начинает выкатку"
    argocd_refresh || warn "Не достучался до кластера, Argo CD сам заметит коммит за 30 секунд"
    exit 0
  fi
  sleep 1
done
die "PR $number не сливается, посмотри его в браузере"
