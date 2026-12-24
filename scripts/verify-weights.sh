#!/usr/bin/env bash
# Приёмка модели от дата-инженеров. Пускает дальше, только если:
#   1. веса в safetensors, pickle-файлов нет (pickle при загрузке выполняет любой код);
#   2. контрольные суммы сходятся и покрывают каждый файл;
#   3. заголовок safetensors читается, то есть это не переименованный pickle.
#   verify-weights.sh <папка>
source "$(dirname "$0")/lib.sh"
dir="${1:?нужна папка с моделью, например handoff/v1.0.0}"
[[ -d "$dir" ]] || die "Нет папки $dir"

bad="$(find "$dir" -type f \( -iname '*.bin' -o -iname '*.pt' -o -iname '*.pth' -o -iname '*.pkl' -o -iname '*.pickle' -o -iname '*.ckpt' \))"
[[ -z "$bad" ]] || die "Pickle-форматы запрещены, попроси выгрузить safetensors: $bad"
[[ -f "$dir/model.safetensors" ]] || die "Нет $dir/model.safetensors"
ok "Формат: только safetensors"

[[ -f "$dir/SHA256SUMS" ]] || die "Нет $dir/SHA256SUMS: без него нельзя доказать, что файлы те же"
(cd "$dir" && sha256_check SHA256SUMS) || die "Контрольные суммы не сошлись: файлы повреждены или подменены"
extra="$(cd "$dir" && find . -type f ! -name SHA256SUMS | sed 's|^\./||' | LC_ALL=C sort \
  | comm -23 - <(sed 's/^[0-9a-f]* [ *]//' SHA256SUMS | LC_ALL=C sort))"
[[ -z "$extra" ]] || die "Файлы не указаны в SHA256SUMS: $extra"
ok "SHA256: все файлы сходятся"

python3 - "$dir/model.safetensors" <<'PY' || die "model.safetensors повреждён или это не safetensors"
import json, os, struct, sys
path = sys.argv[1]
with open(path, "rb") as f:
    n = struct.unpack("<Q", f.read(8))[0]
    assert 2 <= n <= 100_000_000, "заголовок неправдоподобной длины"
    header = json.loads(f.read(n))
header.pop("__metadata__", None)
end = max(t["data_offsets"][1] for t in header.values())
assert 8 + n + end == os.path.getsize(path), "размер файла не совпадает с заголовком"
print(f"    тензоров: {len(header)}, типы: {sorted({t['dtype'] for t in header.values()})}", file=sys.stderr)
PY
ok "Заголовок safetensors корректен"
[[ -s "$dir/LICENSE" ]] || die "Нет LICENSE: сначала проверь право на коммерческое использование"
ok "Лицензия приложена: $(grep -m1 -E '[^ ]' "$dir/LICENSE" | sed 's/^ *//')"
