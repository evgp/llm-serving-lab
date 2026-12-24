# Инструмент CI: safetensors -> GGUF. В кластер не попадает.
FROM python:3.13-slim
ARG LLAMACPP_VERSION
# Сборка torch только для CPU: обычная тянет гигабайты библиотек CUDA.
ARG TORCH_INDEX=https://download.pytorch.org/whl/cpu
ADD https://codeload.github.com/ggml-org/llama.cpp/tar.gz/refs/tags/${LLAMACPP_VERSION} /tmp/llama.tar.gz
RUN mkdir /llama && tar -xzf /tmp/llama.tar.gz --strip-components=1 -C /llama && rm /tmp/llama.tar.gz
RUN pip install --no-cache-dir torch --index-url "${TORCH_INDEX}" \
 && pip install --no-cache-dir /llama/gguf-py transformers safetensors sentencepiece
ENV PYTHONDONTWRITEBYTECODE=1 HF_HOME=/tmp/hf
ENTRYPOINT ["python", "/llama/convert_hf_to_gguf.py"]
