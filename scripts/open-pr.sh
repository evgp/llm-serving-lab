#!/usr/bin/env bash
# Коммитит изменения в .work/gitops, открывает PR в Gitea и при AUTO_MERGE=1 сливает его.
#   open-pr.sh <ветка> <заголовок>
source "$(dirname "$0")/lib.sh"
branch="$1"; title="$2"
api() { curl -fsS -u "$GIT_USER:$GIT_PASSWORD" -H 'content-type: application/json' "$@"; }
repo="$GIT_API/repos/$GIT_USER/llm-gitops"

if git -C "$GITOPS_DIR" diff --quiet; then ok "В Git уже эта версия, менять нечего"; exit 0; fi
git -C "$GITOPS_DIR" --no-pager diff --unified=0 -- overlays >&2
git -C "$GITOPS_DIR" commit -qam "$title"
git -C "$GITOPS_DIR" push -qf origin "$branch"

body="$(python3 -c 'import json,sys; print(json.dumps({"head":sys.argv[1],"base":"main","title":sys.argv[2]}))' "$branch" "$title")"
# Если PR из этой ветки уже открыт, push его обновил: берём существующий.
number="$(api "$repo/pulls?state=open" | python3 -c '
import json, sys
print(next((p["number"] for p in json.load(sys.stdin) if p["head"]["ref"] == sys.argv[1]), ""))' "$branch")"
if [[ -z "$number" ]]; then
  number="$(api -d "$body" "$repo/pulls" | python3 -c 'import json,sys; print(json.load(sys.stdin)["number"])')"
fi
ok "PR: http://localhost:$GIT_PORT/$GIT_USER/llm-gitops/pulls/$number (логин $GIT_USER / $GIT_PASSWORD)"
if [[ "${AUTO_MERGE:-0}" == 1 ]]; then scripts/merge-pr.sh "$number"; else log "Посмотри diff и слей PR в браузере или командой: make merge PR=$number"; fi
