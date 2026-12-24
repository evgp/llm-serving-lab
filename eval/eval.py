#!/usr/bin/env python3
"""Золотой набор: отвечает ли модель по делу, а не просто кодом 200.

Запускается в CI до публикации весов. Код возврата 0, если доля верных ответов
не ниже порога. Только стандартная библиотека, pip не нужен.

    eval.py --url http://localhost:8000 --model qwen2.5-0.5b-instruct
"""
import argparse
import json
import pathlib
import re
import sys
import urllib.request


def ask(url, model, prompt, api_key):
    body = json.dumps({
        "model": model,
        "messages": [{"role": "user", "content": prompt}],
        "temperature": 0,  # одинаковый ответ при каждом запуске
        "max_tokens": 32,
    }).encode()
    headers = {"content-type": "application/json"}
    if api_key:
        headers["x-api-key"] = api_key
    req = urllib.request.Request(f"{url}/v1/chat/completions", body, headers)
    with urllib.request.urlopen(req, timeout=120) as resp:
        return json.load(resp)["choices"][0]["message"]["content"] or ""


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--url", required=True)
    p.add_argument("--model", required=True)
    p.add_argument("--api-key", default="")
    p.add_argument("--min-pass", type=float, default=0.8, help="минимальная доля верных ответов")
    p.add_argument("--golden", default=pathlib.Path(__file__).with_name("golden.json"))
    args = p.parse_args()

    cases = json.loads(pathlib.Path(args.golden).read_text(encoding="utf-8"))
    passed = 0
    for case in cases:
        try:
            answer = ask(args.url, args.model, case["prompt"], args.api_key)
        except OSError as e:
            answer = f"<ошибка: {e}>"
        good = re.search(case["expect"], answer) is not None
        passed += good
        print(f"  {'PASS' if good else 'FAIL'}  {case['id']:<10} {answer.strip()[:70]!r}")

    score = passed / len(cases)
    print(f"  Итог: {passed}/{len(cases)} ({score:.0%}), порог {args.min_pass:.0%}")
    return 0 if score >= args.min_pass else 1


if __name__ == "__main__":
    sys.exit(main())
