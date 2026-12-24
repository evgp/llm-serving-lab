# RUNBOOK

Часть 1 это сама учёба: восемь шагов от проверки кластера до автоотката. Часть 2 пригодится при аварии.
Все команды выполняй из корня репозитория после `make up`.

Контекст kubectl: `kind-llm-lab`. Если инструменты ставил через `make tools`, добавь их в PATH:

```bash
export PATH="$PWD/.bin:$PATH"
kubectl config use-context kind-llm-lab
```

---

## Часть 1. Путь модели в прод

### 1. Изоляция «GPU-узла»

Дорогой узел должен принимать только модель. Метка с `nodeSelector` притягивает нужные поды,
taint отталкивает все остальные. Одного из двух мало.

```bash
kubectl get nodes -L node-pool,nvidia.com/gpu.present
kubectl describe node llm-lab-worker2 | grep Taints
kubectl get pods -A -o wide --field-selector spec.nodeName=llm-lab-worker2
```

На `llm-lab-worker2` должны быть только поды `llm-*` и системные DaemonSet (kindnet, kube-proxy, node-exporter).

Проверь, что чужой под туда не попадёт, даже если просится сам:

```bash
kubectl run stranger --image=busybox:1.37 --overrides='{"spec":{"nodeSelector":{"node-pool":"gpu"}}}' -- sleep 60
kubectl describe pod stranger | tail -3     # untolerated taint(s)
kubectl delete pod stranger
```

### 2. Веса из OCI-образа

Движок и веса это два разных образа. Новая модель не требует пересобирать 8 ГБ vLLM,
новый vLLM не трогает веса, и у каждого своя версия и подпись.

```bash
POD=$(kubectl -n llm get pod -l app=llm -o jsonpath='{.items[0].metadata.name}')
kubectl -n llm get pod $POD -o jsonpath='{range .spec.volumes[?(@.name=="models")]}{.image}{"\n"}{end}'
kubectl -n llm exec $POD -c engine -- ls -l /models
kubectl -n llm exec $POD -c engine -- touch /models/x     # Read-only file system: так и надо
```

В режиме `WEIGHTS_MODE=initcopy` смотри вместо этого `kubectl -n llm logs $POD -c copy-weights`.

### 3. Приёмка и подписи

```bash
make gates
```

Команда присылает в CI четыре плохие поставки, и каждая отклоняется на своём рубеже:

| Поставка | Кто ловит |
|---|---|
| `pytorch_model.bin` | запрет pickle: такой файл при загрузке может выполнить любой код |
| изменённый файл весов | SHA256SUMS |
| образ без подписи | `cosign verify` |
| целый файл с бессмысленными весами | золотой набор `eval/golden.json` |

Последний случай самый важный: формат, суммы и подпись в порядке, сервер отвечает 200, а ответы мусорные.

Проверить подпись того, что сейчас в проде:

```bash
kubectl -n llm get rollout llm -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}' \
  | xargs scripts/verify-signature.sh
```

Подпись стоит на дайджесте, а не на теге: тег можно перевесить на другой образ, дайджест нельзя.

### 4. Шлюз и сеть

```bash
curl -s -o /dev/null -w '%{http_code}\n' localhost:18080/v1/models                  # 401, нет ключа
curl -s -o /dev/null -w '%{http_code}\n' localhost:18080/metrics                    # 404, служебные пути закрыты
KEY=$(cat .work/api-key-demo)
for i in $(seq 35); do curl -s -o /dev/null -w '%{http_code}\n' -H "x-api-key: $KEY" localhost:18080/v1/models; done | sort | uniq -c
# 30 ответов 200, остальные 429: клиенту demo разрешено 30 запросов в минуту
make network                                                                        # мимо шлюза и наружу хода нет
```

`make network` проверяет политики настоящими запросами. Манифест NetworkPolicy сам ничего не блокирует,
это делает сетевой плагин, и если он не справился, ошибок не будет. Скрипт в таком случае скажет, что чинить.

### 5. Пробы

Удали под и смотри, как поднимается новый:

```bash
kubectl -n llm delete pod -l app=llm --wait=false
kubectl -n llm get pods -w                                        # Ctrl+C, когда станет 1/1
kubectl -n llm get events --field-selector reason=Unhealthy       # Startup probe failed: это нормально
```

| Проба | Вопрос | Что будет при провале |
|---|---|---|
| startup | модель загрузилась и ответила на первый запрос? | ждём, до 5 минут |
| readiness | можно слать трафик? | под убирают из балансировки, он живёт |
| liveness | движок завис намертво? | перезапуск |

Стартовая проба просит у модели настоящий токен. Первый запрос к vLLM компилирует ядра и на ноутбуке идёт
секунд 15, и лучше его подождёт проба, чем пользователь.

### 6. Новая версия через канарейку

Нужны три терминала. Без фонового трафика анализировать нечего, и релиз встанет на паузу.

```bash
make traffic                      # терминал 1: ровная нагрузка на 15 минут
make watch                        # терминал 2: релиз вживую
```

```bash
make release VERSION=v1.1.0       # терминал 3: дата-инженеры прислали версию
make promote VERSION=v1.1.0       # CI: приёмка, eval, образ, подпись, PR
make merge PR=1                   # номер напечатал make promote; можно слить и в браузере
```

Дальше всё идёт само, минут шесть:

1. Argo CD видит коммит и сначала греет новый образ на узлах (DaemonSet `llm-prepull`).
2. Rollouts поднимает под новой версии и отдаёт ему 10% запросов.
3. Через минуту начинается анализ: ошибки, TTFT, задержка по сравнению со старой версией.
4. Если всё хорошо, 50%, ещё минута и 100%.

```bash
kubectl -n llm get httproute llm -o jsonpath='{.spec.rules[0].backendRefs[*].weight}{"\n"}'   # 90 10
kubectl -n llm get analysisrun
kubectl -n llm describe analysisrun | grep -E 'Name:|Value:|Phase:' | tail -30
```

В Grafana открой «LLM Serving»: «TTFT p95 по версиям» и «Доля трафика».

### 7. Плохая версия и автооткат

Трафик из шага 6 должен идти. Дождись, пока прошлый релиз закончится (`make status` показывает Healthy).

```bash
make canary-slow                  # движок, который думает лишние 15 секунд
make watch
```

Под новой версии здоров: пробы зелёные, метрики самого движка хорошие. Но шлюз видит, что канарейка
в разы медленнее старой версии. Анализ проваливается, трафик возвращается на старую:

```text
RolloutAborted: ... Metric "latency-vs-stable" assessed Failed due to failed (2) > failureLimit (1)
```

Пользователей задело не больше 10% запросов и примерно на полторы минуты.

**Откат трафика это ещё не откат релиза.** В Git по-прежнему плохая версия, приложение в Argo CD горит Degraded.
Закончи дело:

```bash
make revert                       # git revert последнего коммита
make status                       # Healthy
```

То же с ошибками 500: `make canary-broken`, причина будет `error-rate`, потом снова `make revert`.

### 8. Автоскейлинг по очереди

Останови `make traffic` (Ctrl+C) и дай больше клиентов, чем помещается в батч (у нас 4 запроса):

```bash
make load CLIENTS=10 DURATION=180                         # терминал 1
kubectl -n llm get hpa -w                                 # терминал 2
```

Очередь растёт, KEDA просит вторую реплику, через минуту она начинает отвечать и очередь падает.
Лишнюю реплику уберут минуты через две-три после нагрузки.

Запомни эту минуту: столько пользователи ждут при внезапном всплеске, а с моделью на десятки гигабайт
ждать придётся минут пять и больше. Поэтому к известному пику готовятся заранее,
пример `cron`-триггера лежит в `gitops/base/scaledobject.yaml`.

---

## Часть 2. Пять типовых аварий

Начинай всегда одинаково:

```bash
make status
kubectl -n llm get events --sort-by=.lastTimestamp | tail -20
```

Запросы к Prometheus выполняй на http://localhost:19090.

### 1. Под висит в Pending

```bash
kubectl -n llm describe pod -l app=llm | grep -A5 FailedScheduling
```

| В событии | Причина | Что делать |
|---|---|---|
| `untolerated taint` | нет toleration | сравнить `tolerations` с `kubectl describe node llm-lab-worker2` |
| `didn't match Pod's node affinity/selector` | нет узла с меткой | `kubectl get nodes -L nvidia.com/gpu.present` |
| `Insufficient memory`, `Insufficient cpu` | нет места | добавить узел или уменьшить requests. В облаке ещё проверить GPU-квоту и логи Karpenter |

Как повторить: в `.work/gitops/components/engine-vllm/rollout.yaml` поставь `memory: 400Gi` в requests, сделай commit и push.

### 2. Перезапуски при старте

```bash
kubectl -n llm get pod -l app=llm -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.status.containerStatuses[0].lastState.terminated.reason}{" "}{.status.containerStatuses[0].lastState.terminated.exitCode}{"\n"}{end}'
kubectl -n llm logs -l app=llm -c engine --previous --tail=30
```

| Видно | Причина | Что делать |
|---|---|---|
| `OOMKilled 137` | не хватило обычной RAM при загрузке весов | поднять `limits.memory`, правило: полтора размера весов плюс память движка |
| событие `Startup probe failed`, потом `Killing` | веса грузятся дольше 5 минут | увеличить `failureThreshold` у startupProbe, а не liveness |
| `Error 1` и текст в логе | неверный аргумент или файл модели | читать лог, сверить `args` |

Если это канарейка, пользователи не страдают: она не получит трафик, а через 10 минут Rollouts отменит релиз сам.

Если не поднялась самая первая версия, исправь её в Git и пропусти канарейку, сравнивать всё равно не с чем:
`kubectl argo rollouts promote llm -n llm --full`.

### 3. OOM во время работы

Под поработал, поймал нагрузку и умер.

```promql
max(llm:kv_cache_usage_ratio)
sum(llm:requests_running)
container_memory_working_set_bytes{namespace="llm",container="engine"} / 1024^3
```

Память под контекст равна `токены контекста x одновременные запросы x байты на токен`. Для нашей модели
2048 x 4 x 12 КиБ = 96 МиБ. Увеличишь `--max-model-len` до 32768 и `--max-num-seqs` до 32, получишь 12 ГиБ.

Что делать: уменьшить `--max-model-len` или `--max-num-seqs`, задать `--kv-cache-memory-bytes` явно
(на GPU `--gpu-memory-utilization`), ограничить `max_tokens` на шлюзе.

Живой пример из этой лабы: llama.cpp по умолчанию держит в RAM кеш промптов до 8 ГБ. С лимитом 2 ГБ под работал
десять минут и падал с OOMKilled. Лечится параметром `--cache-ram`.

### 4. Долгий холодный старт

```bash
kubectl -n llm get events --field-selector reason=Pulled -o custom-columns=T:.lastTimestamp,M:.message
kubectl -n llm get ds llm-prepull
docker exec llm-lab-worker2 crictl images | grep -E 'engine|weights'
```

Сообщение `already present on machine` значит, что кеш сработал. `Successfully pulled ... in 4m` значит, что образ качали при старте.

Что делать: проверить, что DaemonSet `llm-prepull` работает на каждом GPU-узле и ссылается на те же дайджесты, что и Rollout.
На новых узлах кеша нет никогда. Там помогают образ узла с готовым кешем, lazy pulling (в ACR это artifact streaming)
и запасная реплика по `cron`.

### 5. Задержка растёт при обычном трафике

Запросов столько же, а TTFT вырос. Обычно закончился KV cache: промпты стали длиннее.

```promql
max(llm:kv_cache_usage_ratio)
sum(llm:requests_waiting)
max(llm:ttft_seconds:p95)
sum(rate(vllm:num_preemptions_total[5m]))
histogram_quantile(0.95, sum by (le) (rate(vllm:request_prompt_tokens_bucket[5m])))
```

| Видно | Значит | Что делать |
|---|---|---|
| KV cache около 100%, есть preemptions | не хватает памяти под контекст | резать длину промпта, больше памяти под кеш, ещё реплика |
| кеш свободен, очередь растёт | упёрлись в `--max-num-seqs` | поднять его, если хватает памяти, или добавить реплик |
| очередь пустая, растёт TPOT | не хватает самих вычислений | меньше запросов в батче или быстрее узел |
| реплик уже максимум | KEDA больше не поможет | поднять `maxReplicaCount` и квоту узлов |

### Алерты

| Алерт | Сценарий |
|---|---|
| `LLMHighTTFT` | 5 |
| `LLMKVCacheNearFull` | 5, потом 3 |
| `LLMQueueGrowingAtMaxReplicas` | 5, последняя строка |
| `LLMHighErrorRate` | логи движка, `make revert`, если недавно был релиз |
| `LLMDown` | 1 и 2 |

Посмотреть их можно на http://localhost:19090/alerts.

### Частые вопросы

**Канарейка встала на паузу с Inconclusive.** Не было трафика, анализу не на чем считать. Запусти `make traffic` и
начни канарейку заново. Команда `promote` тут не подходит: она пустит непроверенную версию дальше.

```bash
kubectl argo rollouts abort llm -n llm
kubectl argo rollouts retry rollout llm -n llm
```

**Можно ли выкатить вторую версию, пока идёт первая?** Можно, но на ноутбуке с vLLM не стоит: одновременно живут три версии по 4 ГБ.

**Сделал `kubectl edit`, а изменения пропали.** Argo CD вернул то, что в Git. Меняй `.work/gitops` и делай push.
