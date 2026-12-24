#!/usr/bin/env bash
# Ставит нужные версии инструментов в .bin/ (в систему ничего не попадает).
source "$(dirname "$0")/lib.sh"
os="$(uname -s | tr '[:upper:]' '[:lower:]')"
case "$(uname -m)" in x86_64|amd64) arch=amd64;; aarch64|arm64) arch=arm64;; *) die "Неизвестная архитектура";; esac
mkdir -p .bin; tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

get() {  # get <имя> <url> [путь внутри архива]
  local name="$1" url="$2" inner="${3:-}"
  [[ -x ".bin/$name" ]] && { ok "$name уже есть"; return; }
  curl -fsSL -o "$tmp/$name" "$url"
  if [[ -n "$inner" ]]; then mkdir "$tmp/x-$name"; tar -xzf "$tmp/$name" -C "$tmp/x-$name"; mv "$tmp/x-$name/$inner" "$tmp/$name"; fi
  install -m 0755 "$tmp/$name" ".bin/$name"; ok "$name"
}
get kind      "https://github.com/kubernetes-sigs/kind/releases/download/v0.33.0/kind-$os-$arch"
get kubectl   "https://dl.k8s.io/release/v1.37.4/bin/$os/$arch/kubectl"
get cosign    "https://github.com/sigstore/cosign/releases/download/v3.1.7/cosign-$os-$arch"
get kustomize "https://github.com/kubernetes-sigs/kustomize/releases/download/kustomize%2Fv5.8.3/kustomize_v5.8.3_${os}_$arch.tar.gz" kustomize
get helm      "https://get.helm.sh/helm-v4.3.3-$os-$arch.tar.gz" "$os-$arch/helm"
get kubectl-argo-rollouts "https://github.com/argoproj/argo-rollouts/releases/download/v1.11.0/kubectl-argo-rollouts-$os-$arch"
