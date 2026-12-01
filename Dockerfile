# syntax=docker/dockerfile:1.7
#
# Pre-baked RunPod training image for Beat This experiments.
# Only open-source tooling lives here: no application code, checkpoints,
# datasets or credentials. Jobs bring their code at runtime
# (`pip install --no-deps -e ...`).
#
# The base is referenced by tag AND digest: the tag keeps it recognisable,
# the digest makes rebuilds reproducible. Its layers are reused unchanged, so a
# RunPod host that already has runpod/pytorch:1.2.0-cu1281-torch280-ubuntu2404
# cached only pulls the small delta added below.
# Base: Ubuntu 24.04, Python 3.12, torch 2.8.0+cu128 / torchaudio 2.8.0 /
# torchvision 0.23.0 (sm_89 Ada and sm_120 Blackwell).
FROM runpod/pytorch:1.2.0-cu1281-torch280-ubuntu2404@sha256:625520378cc41260451a691cca85897216b258fb22f14a7f5947f748fcb3dce3

# What the self-check holds the finished image to.
ARG EXPECT_TORCH=2.8.0+cu128
ARG EXPECT_TORCH_CUDA=12.8
ARG PIN_RCLONE_VERSION=1.75.1
ARG PIN_RCLONE_DEB_SHA256=09c9f7606ed9e31eecc1eec26a89992cf2931a8d2d1a5f0ae2bb1c11630ffb15

LABEL org.opencontainers.image.source="https://github.com/georg-jung/beat-this-runpod-training" \
      org.opencontainers.image.description="RunPod training image for Beat This: runpod/pytorch cu128/torch 2.8.0 + pinned rclone and audio/training Python deps" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.base.name="docker.io/runpod/pytorch:1.2.0-cu1281-torch280-ubuntu2404" \
      org.opencontainers.image.base.digest="sha256:625520378cc41260451a691cca85897216b258fb22f14a7f5947f748fcb3dce3"

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# 1. System packages.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      curl ca-certificates zstd unzip git tmux libsndfile1 ffmpeg \
 && rm -rf /var/lib/apt/lists/*

# 2. Pinned rclone, checksum-verified (pod bootstraps then skip their download).
#    The args must not start with RCLONE_: rclone reads RCLONE_* env vars as
#    flags (RCLONE_VERSION would become --version=...).
RUN curl -fsSL --proto '=https' --tlsv1.2 -o /tmp/rclone.deb \
      "https://downloads.rclone.org/v${PIN_RCLONE_VERSION}/rclone-v${PIN_RCLONE_VERSION}-linux-amd64.deb" \
 && echo "${PIN_RCLONE_DEB_SHA256}  /tmp/rclone.deb" | sha256sum -c - \
 && dpkg -i /tmp/rclone.deb \
 && rm -f /tmp/rclone.deb \
 && test "$(rclone version | head -1)" = "rclone v${PIN_RCLONE_VERSION}"

# 3. Python packages. torch & co. are frozen at the base image's exact builds
#    by a constraints file written BEFORE anything is installed, so pip fails
#    instead of swapping the cu128 wheels for other builds. The file stays in
#    the image; runtime installs can reuse it:
#      pip install -c /opt/beat-this-image/torch-constraints.txt ...
COPY image/requirements.txt /opt/beat-this-image/requirements.txt
RUN D=/opt/beat-this-image \
 && python -m pip list --format=freeze \
      | grep -iE '^(torch|torchaudio|torchvision|triton)==' > "$D/torch-constraints.txt" \
 && grep -q '^torch==' "$D/torch-constraints.txt" \
 && python -c 'import torch; print(f"torch={torch.__version__}\ncuda={torch.version.cuda}")' > "$D/torch-base.txt" \
 && echo "--- base image torch:" && cat "$D/torch-base.txt" "$D/torch-constraints.txt" \
 && if ! grep -qi '^torchaudio==' "$D/torch-constraints.txt"; then \
      ta_ver="$(python -c 'import torch; print(torch.__version__.split("+")[0])')"; \
      python -m pip install --no-cache-dir -c "$D/torch-constraints.txt" \
        --index-url https://download.pytorch.org/whl/cu128 "torchaudio==${ta_ver}" \
      && python -m pip list --format=freeze | grep -i '^torchaudio==' >> "$D/torch-constraints.txt"; \
    fi \
 && python -m pip install --no-cache-dir -c "$D/torch-constraints.txt" -r "$D/requirements.txt" \
 && { python -m pip check || echo "(pip check reports pre-existing conflicts above; not fatal)"; } \
 && python -m pip freeze > "$D/pip-freeze.txt"

# 4. Self-check: fails the build on any drift (CPU only; no GPU needed).
COPY --chmod=755 image/selfcheck.sh /opt/beat-this-image/selfcheck.sh
RUN printf 'EXPECT_TORCH=%s\nEXPECT_TORCH_CUDA=%s\nEXPECT_RCLONE=%s\n' \
      "$EXPECT_TORCH" "$EXPECT_TORCH_CUDA" "$PIN_RCLONE_VERSION" > /opt/beat-this-image/expected.env \
 && /opt/beat-this-image/selfcheck.sh
