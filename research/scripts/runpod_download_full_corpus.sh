#!/usr/bin/env bash
set -euo pipefail

export PYTHONUNBUFFERED=1
export PYTHONIOENCODING=utf-8

python3 -m ctc_model.full_corpus \
  --warsh-data /workspace/warsh-project/source-data/warshData_v10.json \
  --qiraat-mapping /workspace/warsh-project/source-data/kufi-to-madani-last.json \
  --boundary-primitives /workspace/warsh-project/source-data/book-boundary-primitives.json \
  --fatiha-pack /workspace/warsh-project/assets/quran/warsh/al_fatiha.json \
  --output-dir /workspace/warsh-full \
  --download
