# Общие функции. Подключается через source, сам по себе не запускается.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
# make up запоминает выбранный движок, чтобы не писать ENGINE=... перед каждой командой.
if [[ -f .work/choice ]]; then
  read -r saved_engine saved_mode < .work/choice
  ENGINE="${ENGINE:-$saved_engine}"; WEIGHTS_MODE="${WEIGHTS_MODE:-$saved_mode}"
fi
# shellcheck source=../lab.env
set -a; source lab.env; set +a   # set -a: значения видят и дочерние процессы

# Инструменты, которые поставил scripts/install-tools.sh.
export PATH="$PWD/.bin:$PATH"

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*" >&2; }
ok()   { printf '\033[1;32m ok\033[0m %s\n' "$*" >&2; }
warn() { printf '\033[1;33m !!\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mERR\033[0m %s\n' "$*" >&2; exit 1; }

case "$ENGINE" in vllm|llamacpp) ;; *) die "ENGINE должен быть vllm или llamacpp, а не '$ENGINE'";; esac
case "$WEIGHTS_MODE" in image-volume|initcopy) ;; *) die "WEIGHTS_MODE должен быть image-volume или initcopy";; esac

# Папка в gitops/overlays, которую деплоит Argo CD.
OVERLAY="$ENGINE"
if [[ "$WEIGHTS_MODE" == initcopy ]]; then OVERLAY="$ENGINE-initcopy"; fi
export OVERLAY

# Рабочие файлы: ключи, клон GitOps-репозитория. В Git не попадают.
WORK=".work"
GITOPS_DIR="$WORK/gitops"
GIT_URL="http://$GIT_USER:$GIT_PASSWORD@localhost:$GIT_PORT/$GIT_USER/llm-gitops.git"
GIT_API="http://localhost:$GIT_PORT/api/v1"
mkdir -p "$WORK"

K() { kubectl --context "kind-$CLUSTER_NAME" "$@"; }

# Плагины kubectl требуют --context после своего имени.
rollouts() { kubectl argo rollouts --context "kind-$CLUSTER_NAME" -n llm "$@"; }

# sha256sum есть в Linux, в macOS вместо него shasum.
sha256() { if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }
sha256_check() { if command -v sha256sum >/dev/null; then sha256sum --status -c "$@"; else shasum -a 256 -s -c "$@"; fi; }

# Пересчитать SHA256SUMS для всех файлов папки (кроме самого списка).
write_sums() {
  (cd "$1" && find . -type f ! -name SHA256SUMS | sed 's|^\./||' | LC_ALL=C sort \
    | while read -r f; do sha256 "$f"; done > SHA256SUMS)
}

# localhost:5001/repo:tag -> sha256:... (дайджест того, что реально лежит в реестре)
digest_of() {
  local ref="${1#"$REGISTRY"/}"
  curl -fsSI -H 'Accept: application/vnd.oci.image.index.v1+json' \
    -H 'Accept: application/vnd.oci.image.manifest.v1+json' \
    -H 'Accept: application/vnd.docker.distribution.manifest.v2+json' \
    "http://$REGISTRY/v2/${ref%:*}/manifests/${ref##*:}" \
    | tr -d '\r' | awk 'tolower($1)=="docker-content-digest:" {print $2}'
}

# Подставить ${ПЕРЕМЕННЫЕ} в шаблон. Свой вариант envsubst, которого нет в macOS.
render() {
  python3 - "$1" <<'PY'
import os, re, sys
text = open(sys.argv[1], encoding="utf-8").read()
print(re.sub(r"\$\{(\w+)\}", lambda m: os.environ[m.group(1)], text), end="")
PY
}

# Собрать образ, отправить в реестр и подписать. Печатает ссылку с дайджестом.
#   publish <реестр/имя:тег> <аргументы docker build...>
publish() {
  local ref="$1"; shift
  log "Собираю $ref"
  # provenance=false: одна запись в реестре на образ, без служебных манифестов.
  docker build --quiet --provenance=false -t "$ref" "$@" >/dev/null
  push_and_sign "$ref"
}

push_and_sign() {
  local ref="$1" digest
  docker push --quiet "$ref" >/dev/null
  digest="$(digest_of "$ref")"
  [[ "$digest" == sha256:* ]] || die "Реестр не вернул дайджест для $ref"
  scripts/sign.sh "${ref%:*}@$digest"
  echo "$ref@$digest"   # тег для людей, дайджест для точности
}

# Образ весов нужного вида для текущих ENGINE и WEIGHTS_MODE: имя в kustomization.yaml.
weights_name() { if [[ "$WEIGHTS_MODE" == initcopy ]]; then echo weights-init; else echo weights; fi; }

# Свежий клон GitOps-репозитория.
gitops_pull() {
  if [[ ! -d "$GITOPS_DIR/.git" ]]; then git clone -q "$GIT_URL" "$GITOPS_DIR"; fi
  git -C "$GITOPS_DIR" remote set-url origin "$GIT_URL"
  git -C "$GITOPS_DIR" config user.name "llm-lab CI"
  git -C "$GITOPS_DIR" config user.email "ci@llm-lab.local"
  git -C "$GITOPS_DIR" fetch -q origin main
  git -C "$GITOPS_DIR" checkout -q -B main origin/main
  git -C "$GITOPS_DIR" reset -q --hard origin/main
}

# gitops_set <имя в images:> <реестр/имя@sha256:...>
gitops_set() { (cd "$GITOPS_DIR/overlays/$OVERLAY" && kustomize edit set image "$1=$2"); }

# Не ждать 30 секунд, а попросить Argo CD перечитать Git сразу.
argocd_refresh() { K -n argocd annotate application llm argocd.argoproj.io/refresh=normal --overwrite >/dev/null; }
