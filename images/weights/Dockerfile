# Веса модели и больше ничего: ни оболочки, ни Python, ни движка.
# Такой образ нельзя запустить, его только монтируют в под как OCI Image Volume.
# Контекст сборки: handoff/<версия>/, уже проверенный verify-weights.sh.
FROM scratch
# Веса отдельным слоем: если в новой версии поменялся только конфиг,
# узел скачает пару мегабайт, а слой с весами возьмёт из кеша.
COPY --chmod=0444 model.safetensors /model.safetensors
COPY --chmod=0444 LICENSE SHA256SUMS config.json generation_config.json merges.txt tokenizer.json tokenizer_config.json vocab.json /
