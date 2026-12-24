#!/usr/bin/env bash
# Проверка без кластера: синтаксис скриптов и сборка всех оверлеев.
source "$(dirname "$0")/lib.sh"
for f in scripts/*.sh; do bash -n "$f"; done; ok "bash"
python3 - <<'PY'
import ast, json, pathlib
for f in ["eval/eval.py", "images/chaos/proxy.py"]:
    ast.parse(pathlib.Path(f).read_text(encoding="utf-8"))
for f in ["eval/golden.json", "gitops/base/dashboards/llm-serving.json"]:
    json.loads(pathlib.Path(f).read_text(encoding="utf-8"))
PY
ok "python и json"
for o in gitops/overlays/*/; do kustomize build "$o" >/dev/null; ok "$o"; done
