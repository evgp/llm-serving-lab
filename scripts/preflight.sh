#!/usr/bin/env bash
# Проверяет машину до того, как что-то создавать.
source "$(dirname "$0")/lib.sh"
fail=0
for tool in docker kind kubectl helm kustomize cosign kubectl-argo-rollouts git curl python3; do
  command -v "$tool" >/dev/null || { warn "Нет $tool"; fail=1; }
done
(( fail == 0 )) || die "Поставь недостающее: make tools (kind, kubectl, helm, kustomize, cosign) или пакетным менеджером"
docker info >/dev/null 2>&1 || die "Docker не запущен"

cgroup="$(docker info -f '{{.CgroupVersion}}')"
if [[ "$cgroup" != 2 && -z "${ALLOW_CGROUP_V1:-}" ]]; then
  die "Docker работает на cgroup v$cgroup, а kubelet новых версий требует v2.
    WSL2: добавь в %UserProfile%\\.wslconfig секцию [wsl2] со строкой
    kernelCommandLine = cgroup_no_v1=all
    и выполни wsl --shutdown"
fi

mem="$(( $(docker info -f '{{.MemTotal}}') / 1024 / 1024 / 1024 + 1 ))"
cpus="$(docker info -f '{{.NCPU}}')"
if [[ "$ENGINE" == vllm ]]; then need=16; else need=8; fi
(( mem >= need )) || warn "Docker видит ${mem} ГБ RAM, для ENGINE=$ENGINE нужно ${need}. Дай больше или запусти ENGINE=llamacpp"
(( cpus >= 4 )) || warn "Docker видит $cpus CPU, нужно хотя бы 4"
if [[ "$ENGINE" == vllm && "$(uname -m)" == x86_64 && -r /proc/cpuinfo ]] && ! grep -qE 'avx2|avx512f' /proc/cpuinfo; then
  die "vLLM на CPU требует AVX2 или AVX-512. Запусти ENGINE=llamacpp"
fi
ok "Машина подходит: ${cpus} CPU, ${mem} ГБ RAM, движок $ENGINE, веса через $WEIGHTS_MODE"
