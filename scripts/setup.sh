#!/usr/bin/env bash
# Поднимает всю лабу. Можно запускать повторно: сделанное не переделывается.
source "$(dirname "$0")/lib.sh"
arch="$(docker version -f '{{.Server.Arch}}')"; export ARCH="$arch"

scripts/preflight.sh
echo "$ENGINE $WEIGHTS_MODE" > "$WORK/choice"

log "1/8 Реестр образов и Git-сервер рядом с кластером"
docker network inspect kind >/dev/null 2>&1 || docker network create kind >/dev/null
start() {  # start <имя> <аргументы docker run...>
  local name="$1"; shift
  if [[ -z "$(docker ps -aq -f "name=^$name$")" ]]; then docker run -d --restart unless-stopped --network kind --name "$name" "$@" >/dev/null
  else docker start "$name" >/dev/null; fi
}
start "$REGISTRY_NAME" -p "127.0.0.1:$REGISTRY_PORT:5000" registry:3
start "$GIT_NAME" -p "127.0.0.1:$GIT_PORT:3000" \
  -e GITEA__security__INSTALL_LOCK=true -e GITEA__server__ROOT_URL="http://localhost:$GIT_PORT/" \
  -e GITEA__service__DISABLE_REGISTRATION=true -e GITEA__actions__ENABLED=false gitea/gitea:1.27.3
for _ in $(seq 60); do curl -sf "$GIT_API/version" >/dev/null && break; sleep 1; done
docker exec -u git "$GIT_NAME" gitea admin user create --admin --username "$GIT_USER" --password "$GIT_PASSWORD" \
  --email lab@llm-lab.local --must-change-password=false >/dev/null 2>&1 || true   # уже есть
ok "Реестр: $REGISTRY, Git: http://localhost:$GIT_PORT"

log "2/8 Кластер kind: control-plane, обычный узел, «GPU-узел»"
if ! kind get clusters 2>/dev/null | grep -qx "$CLUSTER_NAME"; then
  kind create cluster --name "$CLUSTER_NAME" --config "$KIND_CONFIG" --wait 120s
fi
# localhost внутри узла это сам узел, поэтому объясняем containerd, где искать реестр.
for node in $(kind get nodes --name "$CLUSTER_NAME"); do
  docker exec -i "$node" sh -c "mkdir -p '/etc/containerd/certs.d/$REGISTRY' && cat > '/etc/containerd/certs.d/$REGISTRY/hosts.toml'" \
    <<< "[host.\"http://$REGISTRY_NAME:5000\"]"
done

log "3/8 Мониторинг, KEDA, шлюз"
helm_install() {  # helm_install <релиз> <namespace> <чарт> [аргументы]
  local release="$1" ns="$2" chart="$3"; shift 3
  helm upgrade --install "$release" "$chart" --kube-context "kind-$CLUSTER_NAME" \
    --namespace "$ns" --create-namespace --wait --timeout 15m "$@" >/dev/null
  ok "$release"
}
helm_install monitoring monitoring \
  "https://github.com/prometheus-community/helm-charts/releases/download/kube-prometheus-stack-$PROM_STACK_CHART/kube-prometheus-stack-$PROM_STACK_CHART.tgz" \
  -f platform/monitoring-values.yaml
K apply --server-side --force-conflicts -f "https://github.com/kedacore/keda/releases/download/v$KEDA_VERSION/keda-$KEDA_VERSION.yaml" >/dev/null
K -n keda rollout status deploy/keda-operator --timeout 10m >/dev/null
K -n keda rollout status deploy/keda-metrics-apiserver --timeout 10m >/dev/null
ok keda
helm_install envoy-gateway envoy-gateway-system oci://docker.io/envoyproxy/gateway-helm --version "$ENVOY_GATEWAY_CHART"
K apply -f platform/gateway.yaml >/dev/null

log "4/8 Argo CD и Argo Rollouts"
helm_install argocd argocd \
  "https://github.com/argoproj/argo-helm/releases/download/argo-cd-$ARGOCD_CHART/argo-cd-$ARGOCD_CHART.tgz" \
  -f platform/argocd-values.yaml
values=platform/rollouts-values.yaml
if [[ "$WEIGHTS_MODE" == initcopy ]]; then
  values=platform/rollouts-values-initcopy.yaml
else
  mkdir -p "$WORK/plugin"
  plugin="$WORK/plugin/gatewayapi-plugin"
  [[ -s "$plugin" ]] || curl -fsSL -o "$plugin" \
    "https://github.com/argoproj-labs/rollouts-plugin-trafficrouter-gatewayapi/releases/download/$GATEWAY_PLUGIN_VERSION/gatewayapi-plugin-linux-$ARCH"
  PLUGIN_IMAGE="$(publish "$REGISTRY/rollouts-gatewayapi-plugin:$GATEWAY_PLUGIN_VERSION" -f images/rollouts-plugin/Dockerfile "$WORK/plugin" | tail -1)"
  export PLUGIN_IMAGE
fi
render "$values" > "$WORK/rollouts-values.yaml"
K apply -f platform/rollouts-rbac.yaml >/dev/null
helm_install argo-rollouts argo-rollouts \
  "https://github.com/argoproj/argo-helm/releases/download/argo-rollouts-$ROLLOUTS_CHART/argo-rollouts-$ROLLOUTS_CHART.tgz" \
  -f "$WORK/rollouts-values.yaml"

log "5/8 Модель от дата-инженеров"
scripts/fetch-model.sh v1.0.0

log "6/8 Образы движка и весов: сборка, публикация, подпись"
engine_ref="$(scripts/build-engine.sh good | tail -1)"
weights_ref="$(scripts/build-weights.sh v1.0.0 | tail -1)"

log "7/8 GitOps-репозиторий в Gitea"
if ! curl -sf "$GIT_API/repos/$GIT_USER/llm-gitops" >/dev/null; then
  curl -fsS -o /dev/null -u "$GIT_USER:$GIT_PASSWORD" -H 'content-type: application/json' \
    -d '{"name":"llm-gitops","default_branch":"main"}' "$GIT_API/user/repos"
fi
if ! git ls-remote --exit-code --heads "$GIT_URL" main >/dev/null 2>&1; then
  # Первый коммит: копия папки gitops/. Дальше она живёт своей жизнью в Gitea.
  rm -rf "$GITOPS_DIR"; cp -R gitops "$GITOPS_DIR"
  git -C "$GITOPS_DIR" init -q -b main
  git -C "$GITOPS_DIR" remote add origin "$GIT_URL"
  git -C "$GITOPS_DIR" config user.name "llm-lab CI"
  git -C "$GITOPS_DIR" config user.email "ci@llm-lab.local"
  git -C "$GITOPS_DIR" add -A
  git -C "$GITOPS_DIR" commit -qm "GitOps: начальное состояние"
  git -C "$GITOPS_DIR" push -q origin main
fi
gitops_pull
# Настоящие дайджесты пишем только в ещё не настроенный оверлей, чтобы повторный
# запуск не откатил версию, которую ты уже выкатил.
if grep -q 'newTag: unset' "$GITOPS_DIR/overlays/$OVERLAY/kustomization.yaml"; then
  gitops_set engine "$engine_ref"
  gitops_set "$(weights_name)" "$weights_ref"
  git -C "$GITOPS_DIR" commit -qam "$OVERLAY: модель v1.0.0"
  git -C "$GITOPS_DIR" push -q origin main
fi
ok "http://localhost:$GIT_PORT/$GIT_USER/llm-gitops"

log "8/8 Ключи API и приложение в Argo CD"
K apply -f gitops/base/namespace.yaml >/dev/null
for client in demo loadtest; do
  [[ -s "$WORK/api-key-$client" ]] || python3 -c 'import secrets; print(secrets.token_urlsafe(24), end="")' > "$WORK/api-key-$client"
done
K -n llm create secret generic llm-api-keys --dry-run=client -o yaml \
  --from-file=demo="$WORK/api-key-demo" --from-file=loadtest="$WORK/api-key-loadtest" | K apply -f - >/dev/null
render argocd/application.yaml | K apply -f - >/dev/null
argocd_refresh

log "Жду, пока модель загрузится и ответит на первый запрос (до 10 минут)"
for _ in $(seq 120); do
  phase="$(K -n llm get rollout llm -o jsonpath='{.status.phase}' 2>/dev/null || true)"
  [[ "$phase" == Healthy ]] && break
  sleep 5
done
[[ "$phase" == Healthy ]] || die "Rollout в состоянии '${phase:-нет}'. Смотри: make status и RUNBOOK.md"
for _ in $(seq 60); do
  curl -sf -o /dev/null -H "x-api-key: $(cat "$WORK/api-key-loadtest")" "$GATEWAY_URL/v1/models" && gateway=ready && break
  sleep 5
done
[[ "${gateway:-}" == ready ]] || die "Модель работает, но шлюз не отвечает: kubectl -n envoy-gateway-system get pods"
ok "Модель в проде и отвечает через шлюз"
scripts/urls.sh
