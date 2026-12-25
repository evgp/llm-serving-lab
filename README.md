# LLM в прод на kind: от safetensors до канарейки

**Что нужно от машины**

| | `ENGINE=vllm` (по умолчанию) | `ENGINE=llamacpp` |
|---|---|---|
| RAM, выделенная Docker | 16 ГБ минимум, 20 ГБ удобно | 8 ГБ |
| CPU | 4 минимум, 6-8 удобно, нужен AVX2 или AVX-512 | 4 |
| Свободный диск | около 40 ГБ | около 20 ГБ |

Работает в Linux, WSL2 и macOS с Docker. Нужен cgroup v2: kubelet новых версий на v1 не стартует.
`make preflight` проверит всё это и подскажет, что поправить.

В WSL клонируй из терминала WSL в домашнюю папку (`cd ~`), а не в `/mnt/c`: диск Windows оттуда
работает заметно медленнее. Если скрипт падает с `bash\r`, значит, клон старый и сделан с
Windows-переносами строк: склонируй репозиторий заново.

## О чём лаба

Дата-инженеры отдали тебе модель: папку с `safetensors` и контрольными суммами. Твоя задача
довести её до прода: проверить, упаковать, подписать, выкатить через GitOps, следить за метриками,
масштабировать по очереди и автоматически откатить плохую версию. Модель маленькая
(Qwen2.5-0.5B-Instruct), GPU изображает обычный узел с taint, всё остальное настоящее.

Лаба повторяет архитектуру из видео
[How to Deploy an LLM on Kubernetes in Production](https://www.youtube.com/watch?v=9Y-vhXFpPVs).

```mermaid
flowchart LR
  DE[Дата-инженеры<br/>handoff/v1.1.0] --> CI[ci-promote.sh<br/>sha256, eval, cosign]
  CI -->|образ весов| REG[(Реестр<br/>:5001)]
  CI -->|pull request| GIT[(Gitea<br/>llm-gitops)]
  GIT --> ARGO[Argo CD]
  ARGO --> RO[Argo Rollouts<br/>10% - анализ - 50% - 100%]
  U[Клиент<br/>x-api-key] --> GW[Envoy Gateway<br/>ключ, rate limit]
  GW -->|90%| S[stable]
  GW -->|10%| C[canary]
  subgraph GPU["«GPU-узел» с taint nvidia.com/gpu"]
    S
    C
  end
  REG -.->|Image Volume /models| S
  REG -.->|Image Volume /models| C
  S --> P[Prometheus]
  C --> P
  GW --> P
  P --> G[Grafana, алерты]
  P -->|очередь| K[KEDA]
  P -->|ошибки, TTFT| RO
  K -->|1..2 реплики| RO
```

## Быстрый старт

```bash
git clone https://github.com/evgp/llm-serving-lab && cd llm-serving-lab
make tools       # kind, kubectl, helm, kustomize, cosign в .bin/, систему не трогает
make up          # первый раз 15-30 минут, почти всё время уходит на скачивание
make chat Q="What is Kubernetes?"
make urls        # адреса Grafana, Argo CD, Git и пароли
```

Не хватает памяти: `ENGINE=llamacpp make up`. Выбор запоминается, дальше команды те же.

Потом открой **[RUNBOOK.md](RUNBOOK.md)** и пройди его по шагам. Там сама учёба: проверка каждого слоя,
релиз новой версии, два автоотката, автоскейлинг и пять типовых аварий.

```bash
make down        # удалить кластер, реестр и Git-сервер
```

![Дашборд во время канарейки](docs/grafana.png)

На скриншоте настоящий прогон: слева всплеск нагрузки, на который KEDA добавила реплику,
справа канарейка v1.1.0, две линии на графиках это старая и новая версии.

## Что где лежит

```text
llm-serving-lab/
├── README.md, RUNBOOK.md
├── Makefile                    все команды, список по make
├── lab.env                     версии, порты, выбор движка
├── kind/kind-config.yaml       3 узла, один с меткой и taint GPU
├── platform/                   то, чем владеет платформенная команда
│   ├── gateway.yaml            Envoy Gateway: вход в кластер
│   ├── monitoring-values.yaml  Prometheus, Grafana, Alertmanager
│   ├── argocd-values.yaml
│   └── rollouts-*.yaml         Argo Rollouts, плагин Gateway API, права
├── argocd/application.yaml     что и откуда деплоить
├── gitops/                     начальное состояние GitOps-репозитория
│   ├── base/                   Rollout, сервисы, маршрут, политики, KEDA, алерты, дашборд
│   ├── components/
│   │   ├── engine-vllm, engine-llamacpp           аргументы, ресурсы, метрики движка
│   │   └── weights-image-volume, weights-initcopy способ доставки весов
│   └── overlays/               vllm, llamacpp и их варианты -initcopy
├── images/                     Dockerfile весов, llama.cpp, плагина и «плохих» движков
├── eval/                       золотой набор и eval.py
└── scripts/                    setup, ci-promote, sign, verify, load_test и другие
```

`handoff/` (модели) и `.work/` (ключи, клон GitOps-репозитория) создаются на месте и в Git не попадают.

`gitops/` копируется в Gitea один раз, при первом `make up`. Дальше источник правды там:
меняй файлы в `.work/gitops`, делай commit и push, Argo CD подхватит.

## Настройки

| Переменная | Значения | Зачем |
|---|---|---|
| `ENGINE` | `vllm`, `llamacpp` | vLLM это то, что стоит в проде: настоящие TTFT, TPOT, KV cache. llama.cpp легче, но часть метрик приближённая |
| `WEIGHTS_MODE` | `image-volume`, `initcopy` | Как веса попадают в под. `initcopy` нужен кластерам без Image Volumes (до 1.35 их надо включать вручную, GA в 1.36) |

Повторный `ENGINE=... make up` на живом кластере выкатит другой движок как обычную канарейку.

## Лаба и настоящий прод

| Слой | В лабе | В проде (AKS) |
|---|---|---|
| Узлы GPU | worker с меткой и taint | отдельный node pool, Node Auto Provisioning (Karpenter), GPU Operator, `limits: nvidia.com/gpu: 1` |
| Реестр | `registry:3` | ACR с приватным доступом |
| Подпись | пара ключей cosign | keyless через OIDC или ключ в Key Vault |
| CI | `ci-promote.sh` | GitHub Actions или Azure DevOps, те же четыре шага |
| Git | Gitea | GitHub или Azure Repos, PR с ревью |
| Ключи API | Secret из `setup.sh` | Key Vault и External Secrets, клиенты через APIM |
| Rate limit | локальный, на каждый под Envoy | общий счётчик на всех (Redis или APIM), лучше по токенам |
| Скейлинг | KEDA по очереди, узлы постоянные | KEDA для подов и Karpenter для узлов |
| Метрики GPU | нет | DCGM exporter |

**Чего лаба не делает.** Кластер не проверяет подписи при запуске подов: их проверяет CI. В проде добавляют
admission-политику (Kyverno или Ratify), пример есть в
[devsecops-lab](https://github.com/evgp/devsecops-lab). Платформа ставится скриптом через Helm, а не через Argo CD:
так проще увидеть, из чего она состоит.

## Версии

Kubernetes 1.37 (kind 0.33), vLLM 0.35.0, llama.cpp b13702, Argo CD 3.6.7, Argo Rollouts 1.11.0 с плагином
Gateway API 0.18.0, KEDA 2.21.2, Envoy Gateway 1.10.1, kube-prometheus-stack 96.9.5, cosign 3.1.7.
Модель [Qwen2.5-0.5B-Instruct](https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct), лицензия Apache 2.0.
