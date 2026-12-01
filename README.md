# beat-this-runpod-training

A pre-baked RunPod GPU image for [Beat This](https://github.com/CPJKU/beat_this)
training jobs, published to GitHub Container Registry:

```
ghcr.io/georg-jung/beat-this-runpod-training
```

It holds only open-source tooling. No application code, checkpoints, datasets
or credentials are baked in: jobs bring their code at runtime and install it
with `pip install --no-deps -e ...`.

## What is in it

| Layer | Contents |
|---|---|
| Base | `runpod/pytorch:1.2.0-cu1281-torch280-ubuntu2404`, pinned by digest: Ubuntu 24.04, Python 3.12, CUDA 12.8.1, torch 2.8.0+cu128, torchaudio 2.8.0, torchvision 0.23.0 (Ada `sm_89` and Blackwell `sm_120`). Its layers are reused unchanged, so a RunPod host with the base cached pulls only the delta below. |
| apt | `curl ca-certificates zstd unzip git tmux libsndfile1 ffmpeg` |
| rclone | v1.75.1 from the official `.deb`, SHA-256 verified |
| pip | exact pins in [`image/requirements.txt`](image/requirements.txt): einops, rotary-embedding-torch, soxr, pytorch-lightning, pandas, mir_eval, soundfile, scipy, scikit-learn, wandb, pytest, pyyaml, tqdm |

Under `/opt/beat-this-image/` the image keeps:

- `torch-constraints.txt`: the base image's exact torch/torchaudio/torchvision/triton
  builds. Written before any pip install and passed as `-c`, so pip fails rather
  than replace the cu128 wheels. Runtime installs can use it the same way:
  `pip install -c /opt/beat-this-image/torch-constraints.txt ...`
- `pip-freeze.txt`: the full Python environment as built.
- `selfcheck.sh`: the build-time check (torch/CUDA unchanged from the base,
  every package imports, rclone/zstd/unzip/ffmpeg work). It runs during
  `docker build` and fails the build on drift; rerun it on a pod with
  `bash /opt/beat-this-image/selfcheck.sh`.

## Tags

`:latest` is never published. Use one of:

| Tag | When | Mutability |
|---|---|---|
| `sha-<short>` | every build of `main` | one per commit |
| `cu128-torch280-vN` | git tag `vN`, or a manual run with a `tag` input | immutable: the workflow refuses to overwrite it |
| `@sha256:...` | printed in each run's summary | immutable; pin this in job specs |

Pull requests build the image and run the self-check without pushing.

## Releasing a new version

1. Change `Dockerfile` and/or `image/` on a branch; the PR build must pass.
2. Merge to `main`. That build publishes `sha-<short>`.
3. Tag the merge commit and push the tag:

   ```bash
   git tag v2 && git push origin v2
   ```

   If `sha-<short>` already exists for that commit, the workflow points
   `cu128-torch280-v2` at the same manifest (same digest) without rebuilding.
   A manual run (**Actions → build → Run workflow**, `tag` = `cu128-torch280-v2`)
   does the same.
4. Copy the `@sha256:...` digest from the run summary into the job specs.

Changing the base image or CUDA/torch line means changing the `FROM` line, the
`EXPECT_TORCH*` build args and the `FLAVOR` in the workflow together.

## One-time setup: make the package public

GHCR creates a new package as **private**. After the first push, open the
package (**github.com/georg-jung → Packages → beat-this-runpod-training →
Package settings**) and use **Change visibility → Public**, so RunPod can pull
without registry credentials. Check with:

```bash
docker manifest inspect ghcr.io/georg-jung/beat-this-runpod-training:cu128-torch280-v1
```

(run while logged out of ghcr.io).

## Build notes

The base image is about 12 GB compressed. The workflow frees disk on the
`ubuntu-latest` runner first (and moves Docker's data-root to `/mnt` when that
disk has more room), builds `linux/amd64` only, and pushes straight from
BuildKit with `load: false` so the image is never copied into the local Docker
daemon. Provenance/SBOM attestations are off, so the published digest is the
single-platform image manifest.

## License

[MIT](LICENSE) for this repository. The image contains third-party software
under its own licenses, including the NVIDIA CUDA components inherited from the
base image.
