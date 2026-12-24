#!/usr/bin/env bash
# Имитация CI: путь модели от приёмки до pull request в GitOps-репозиторий.
#   ci-promote.sh v1.1.0              открыть PR, решение о слиянии за человеком
#   AUTO_MERGE=1 ci-promote.sh v1.1.0 слить сразу
# Скрипт не ходит в кластер: у CI нет к нему доступа, деплоит Argo CD.
source "$(dirname "$0")/lib.sh"
version="${1:?нужна версия, например v1.1.0}"

log "1/4 Приёмка: формат, контрольные суммы, лицензия"
scripts/verify-weights.sh "handoff/$version"

log "2/4 Качество: золотой набор"
scripts/eval-local.sh "$version"

log "3/4 Образ весов: сборка, публикация, подпись"
ref="$(scripts/build-weights.sh "$version" | tail -1)"

log "4/4 Pull request в GitOps-репозиторий"
gitops_pull
branch="promote/$version-$OVERLAY"
git -C "$GITOPS_DIR" checkout -q -B "$branch"
gitops_set "$(weights_name)" "$ref"
scripts/open-pr.sh "$branch" "Модель $MODEL_NAME $version ($OVERLAY)"
