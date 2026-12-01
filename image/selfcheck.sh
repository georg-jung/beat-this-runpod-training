#!/usr/bin/env bash
# Self-check for the baked image. Runs on CPU during `docker build` (a failure
# fails the build) and can be rerun on a pod: bash /opt/beat-this-image/selfcheck.sh
set -euo pipefail

D=/opt/beat-this-image
# EXPECT_TORCH, EXPECT_TORCH_CUDA, EXPECT_RCLONE (written at build time)
set -a
# shellcheck source=/dev/null
source "$D/expected.env"
set +a

echo "== tools"
got_rclone="$(rclone version | head -1)"
[[ "$got_rclone" == "rclone v${EXPECT_RCLONE}" ]] \
  || { echo "rclone drift: got '$got_rclone', want 'rclone v${EXPECT_RCLONE}'" >&2; exit 1; }
echo "$got_rclone"
zstd --version
unzip -v | head -1
ffmpeg -hide_banner -version | head -1
tmux -V
git --version

echo "== python"
python - <<'PY'
import importlib
import os
import sys

D = "/opt/beat-this-image"
want_torch = os.environ["EXPECT_TORCH"]
want_cuda = os.environ["EXPECT_TORCH_CUDA"]
base = dict(line.split("=", 1) for line in open(f"{D}/torch-base.txt").read().split())

import torch

got = {"torch": torch.__version__, "cuda": str(torch.version.cuda)}
for key, want in (("torch", want_torch), ("cuda", want_cuda)):
    if got[key] != want or got[key] != base[key]:
        sys.exit(f"{key} drift: got {got[key]!r}, expected {want!r}, base image had {base[key]!r}")
print(f"python {sys.version.split()[0]}  torch {torch.__version__}  cuda {torch.version.cuda}")

mods = [
    "torchaudio", "pytorch_lightning", "lightning_fabric", "einops",
    "rotary_embedding_torch", "soxr", "soundfile", "numpy", "pandas", "scipy",
    "sklearn", "mir_eval", "wandb", "pytest", "yaml", "tqdm",
]
for name in mods:
    m = importlib.import_module(name)
    print(f"  {name:24s} {getattr(m, '__version__', '?')}")

import torchaudio
if torchaudio.__version__.split("+")[0] != torch.__version__.split("+")[0]:
    sys.exit(f"torchaudio {torchaudio.__version__} does not match torch {torch.__version__}")

# Small functional checks: numpy<->torch interop, libsndfile, soxr.
import io
import numpy as np
import soundfile as sf
import soxr

x = np.sin(np.linspace(0, 2 * np.pi * 440, 22050, dtype=np.float32))
t = torch.from_numpy(x)
assert t.dtype == torch.float32 and np.array_equal(t.numpy(), x)
buf = io.BytesIO()
sf.write(buf, x, 22050, format="WAV", subtype="FLOAT")
buf.seek(0)
y, sr = sf.read(buf, dtype="float32")
assert sr == 22050 and np.array_equal(x, y)
assert soxr.resample(y, 22050, 44100).shape[0] == 44100
print(f"cuda available here: {torch.cuda.is_available()} (False during docker build is expected)")
PY
echo "selfcheck OK"
