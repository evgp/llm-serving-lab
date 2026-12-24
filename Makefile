SHELL := /bin/bash
.DEFAULT_GOAL := help
VERSION ?= v1.1.0
CLIENTS ?= 8
DURATION ?= 120

help: ## Список команд
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-14s %s\n", $$1, $$2}'

tools: ## Поставить kind, kubectl, helm, kustomize, cosign в .bin/
	@scripts/install-tools.sh
preflight: ## Проверить Docker, cgroup v2, RAM и инструменты
	@scripts/preflight.sh
up: ## Поднять всё: кластер, платформу, модель v1.0.0
	@scripts/setup.sh
down: ## Удалить кластер, реестр и Git-сервер
	@scripts/teardown.sh
urls: ## Адреса и пароли
	@scripts/urls.sh
status: ## Релиз, поды, веса трафика, KEDA
	@scripts/status.sh
watch: ## Следить за канарейкой вживую
	@source scripts/lib.sh && rollouts get rollout llm --watch
chat: ## Спросить модель: make chat Q="What is Kubernetes?"
	@scripts/chat.sh "$(Q)"
load: ## Перегрузить модель, чтобы сработала KEDA: CLIENTS=8 DURATION=120
	@scripts/load_test.sh $(CLIENTS) $(DURATION)
traffic: ## Ровный фоновый трафик на 15 минут, нужен для канарейки
	@MAX_TOKENS=16 scripts/load_test.sh 3 900

gates: ## Показать, как CI отклоняет pickle, подмену, неподписанный образ и плохую модель
	@scripts/demo-gates.sh
release: ## «Дата-инженеры» присылают новую версию: VERSION=v1.1.0
	@scripts/make-release.sh $(VERSION)
promote: ## CI: проверить, оценить, подписать, открыть PR: VERSION=v1.1.0
	@scripts/ci-promote.sh $(VERSION)
merge: ## Слить PR: PR=1
	@scripts/merge-pr.sh $(PR)
canary-slow: ## Выкатить медленный движок и увидеть автооткат
	@scripts/set-engine.sh slow
canary-broken: ## Выкатить движок с ошибками 500 и увидеть автооткат
	@scripts/set-engine.sh broken
revert: ## Отменить последний коммит в GitOps-репозитории
	@scripts/revert.sh
network: ## Проверить, что NetworkPolicy действительно блокирует
	@scripts/check-network.sh
validate: ## Проверить манифесты и скрипты без кластера
	@scripts/validate.sh

.PHONY: $(shell grep -hoE '^[a-z-]+:' $(MAKEFILE_LIST) | tr -d ':')
