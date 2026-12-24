#!/usr/bin/env bash
# Меняет образ движка через GitOps в обход eval, как сделал бы торопливый коллега.
#   set-engine.sh slow | broken | good
source "$(dirname "$0")/lib.sh"
variant="${1:?slow, broken или good}"
ref="$(scripts/build-engine.sh "$variant" | tail -1)"
gitops_pull
branch="engine/$variant"
git -C "$GITOPS_DIR" checkout -q -B "$branch"
gitops_set engine "$ref"
AUTO_MERGE=1 scripts/open-pr.sh "$branch" "Движок $ENGINE: $variant"
