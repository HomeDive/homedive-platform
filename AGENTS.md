# AGENTS.md - HomeDive Platform

This repository orchestrates local development for the HomeDive stack.

## Scope

- Repository type: orchestration/meta-repo
- Submodules under `services/`:
  - `backend`
  - `frontend`
  - `data`

## Source of Truth

- Stack workflow lives in platform scripts:
  - `scripts/setup.sh`
  - `scripts/run.sh`
  - `scripts/build_data.sh`
- Infrastructure workflow lives in:
  - `infra/aws/terraform`
  - `infra/aws/README.md`

## Local Workflow

1. Setup platform and submodules:
   - `./scripts/setup.sh`
2. Build data artifacts (required for tileserver):
   - `./scripts/build_data.sh`
3. Run dev stack in containers:
   - `./scripts/run.sh`

Disable services when needed:
- `./scripts/run.sh --disable ollama`
- `./scripts/run.sh --disable tileserver`
- `./scripts/run.sh --disable tileserver,ollama`

## Environment Files

Populate secrets/values from Dashlane into:
- `services/backend/.env`
- `services/frontend/.env.local`
- `services/data/.env`

Keep each repo's `.env.example` up to date with every env var that repo uses. Keep Terraform variables and defaults aligned with those env vars whenever infrastructure wiring depends on them.

## Data Contract (Cross-Repo)

`services/data` produces artifacts consumed by `services/backend`:
- `manifest.json`
- `feature_meta.json`
- `features_raw_data.parquet`
- `features_bucketed_data.parquet`
- `features_rankings_data.parquet`
- `features_normalised_centred_data.parquet`

Backend validates checksums from `manifest.json` on startup.

## Commits and pre-commit hook

Commits trigger a pre-commit hook that runs the test suite. The hook must be allowed to complete; do not circumvent it (e.g. with `--no-verify` or any other means).

## Change Policy

- Keep orchestration logic in platform scripts.
- Do not reintroduce host-run service modes here; dev mode is containerized.
- If changing the data artifact contract, update both `services/data` and `services/backend` in the same change.
- Keep service names as `frontend`, `backend`, `tileserver`, `ollama` in platform scripts.

## AWS Deployment

- Terraform applies from `infra/aws/terraform`.
- `frontend`, `backend`, and `tileserver` are always-on ECS services.
- `data` is build/release style (artifact producer), not an always-on service.
