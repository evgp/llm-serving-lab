#!/usr/bin/env bash
# Изображает новую поставку от дата-инженеров на основе v1.0.0.
#   make-release.sh v1.1.0            нормальная версия: другие параметры генерации
#   make-release.sh v1.2.0 garbled    «сломанное обучение»: веса целые, ответы бессмысленные
#   make-release.sh v1.3.0 pickle     вместо safetensors прислали pytorch_model.bin
#   make-release.sh v1.4.0 tampered   файл изменили после подсчёта контрольных сумм
source "$(dirname "$0")/lib.sh"
version="${1:?нужна версия}"; kind="${2:-good}"
src="handoff/v1.0.0"; dest="handoff/$version"
[[ "$version" != v1.0.0 ]] || die "v1.0.0 это исходная модель, её не перезаписываем"
[[ -f "$src/SHA256SUMS" ]] || die "Сначала scripts/fetch-model.sh"
rm -rf "$dest"; cp -R "$src" "$dest"

case "$kind" in
  good)
    python3 - "$dest/generation_config.json" "$version" <<'PY'
import json, sys
path, version = sys.argv[1:]
cfg = json.load(open(path))
cfg.update(temperature=0.3, repetition_penalty=1.05, release=version)
json.dump(cfg, open(path, "w"), indent=2)
PY
    write_sums "$dest" ;;
  garbled)
    # Затираем шумом данные весов, заголовок не трогаем: файл остаётся правильным safetensors.
    python3 - "$dest/model.safetensors" <<'PY'
import json, random, struct, sys
rng = random.Random(0)
with open(sys.argv[1], "r+b") as f:
    n = struct.unpack("<Q", f.read(8))[0]
    header = json.loads(f.read(n))
    for name, t in header.items():
        if name.endswith("mlp.down_proj.weight"):
            start, end = t["data_offsets"]
            f.seek(8 + n + start)
            # bfloat16 0x3C00..0x3DFF: небольшие числа с беспорядочными значениями
            f.write(b"".join(struct.pack("<H", rng.randrange(0x3C00, 0x3E00)) for _ in range(4096)) * ((end - start) // 8192))
PY
    write_sums "$dest" ;;
  pickle)
    mv "$dest/model.safetensors" "$dest/pytorch_model.bin"; write_sums "$dest" ;;
  tampered)
    printf 'x' | dd of="$dest/model.safetensors" bs=1 seek=500000000 conv=notrunc status=none ;;
  *) die "Вид поставки: good, garbled, pickle или tampered" ;;
esac
ok "Поставка $version ($kind) лежит в $dest"
