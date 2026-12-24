#!/usr/bin/env bash
# Откат по GitOps: отменяет последний коммит в GitOps-репозитории.
# После авто-отката канарейки трафик уже на старой версии, но в Git всё ещё плохая.
source "$(dirname "$0")/lib.sh"
gitops_pull
[[ "$(git -C "$GITOPS_DIR" rev-list --count HEAD)" -gt 1 ]] || die "В GitOps-репозитории только начальный коммит"
git -C "$GITOPS_DIR" revert --no-edit HEAD >/dev/null
git -C "$GITOPS_DIR" push -q origin main
ok "Отменено: $(git -C "$GITOPS_DIR" log -1 --format=%s)"
argocd_refresh
