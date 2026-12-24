#!/usr/bin/env bash
# Удаляет кластер, реестр и Git-сервер. Модель в handoff/ остаётся, чтобы не качать снова.
source "$(dirname "$0")/lib.sh"
kind delete cluster --name "$CLUSTER_NAME"
docker rm -f -v "$REGISTRY_NAME" "$GIT_NAME" >/dev/null 2>&1 || true
rm -rf "$GITOPS_DIR" "$WORK/plugin" "$WORK/rollouts-values.yaml" "$WORK/choice"
ok "Лаба удалена. Скачанная модель и ключи остались в handoff/ и .work/, их можно удалить вручную"
