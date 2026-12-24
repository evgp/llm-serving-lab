#!/usr/bin/env bash
# Состояние одним экраном: релиз, поды и узлы, веса трафика, KEDA, Argo CD.
source "$(dirname "$0")/lib.sh"
rollouts get rollout llm --no-color
echo; K -n llm get pods -o wide
echo; echo "Трафик: $(K -n llm get httproute llm -o jsonpath='{range .spec.rules[0].backendRefs[*]}{.name}={.weight}% {end}')"
echo; K -n llm get hpa
echo; K -n argocd get application llm
