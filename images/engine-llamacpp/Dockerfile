# Лёгкий движок для слабых машин: готовый бинарник llama.cpp на Ubuntu.
# Для vLLM свой Dockerfile не нужен: берём официальный образ vllm/vllm-openai-cpu.
FROM ubuntu:24.04 AS download
ARG LLAMACPP_VERSION
ARG TARGETARCH
RUN apt-get update && apt-get install -y --no-install-recommends curl ca-certificates
RUN case "$TARGETARCH" in amd64) a=x64;; arm64) a=arm64;; *) echo "нет сборки для $TARGETARCH"; exit 1;; esac \
 && mkdir -p /opt/llama \
 && curl -fsSL "https://github.com/ggml-org/llama.cpp/releases/download/${LLAMACPP_VERSION}/llama-${LLAMACPP_VERSION}-bin-ubuntu-${a}.tar.gz" \
  | tar -xz --strip-components=1 -C /opt/llama

FROM ubuntu:24.04
# curl нужен стартовой пробе, libgomp1 нужен llama.cpp для многопоточности.
RUN apt-get update && apt-get install -y --no-install-recommends curl libgomp1 \
 && rm -rf /var/lib/apt/lists/*
COPY --from=download /opt/llama /opt/llama
ENV LD_LIBRARY_PATH=/opt/llama
USER 65532:65532
ENTRYPOINT ["/opt/llama/llama-server"]
