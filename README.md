# HomeDive Platform

This repo orchestrates HomeDive for development and testing.

## Services

- `backend`
- `frontend`
- `tileserver`
- `ollama`
- `data` (build-only via `build_data.sh`)

## Setup

```sh
./scripts/setup.sh
```

Initialises submodules, installs hooks, creates env files, and builds Docker images.

## Pull Submodule Changes

```sh
./scripts/pull.sh
```

Updates submodules to the latest `main` without touching any submodule that has local changes or untracked files.

## Environment Variable Files

Fill in the required environment varibles from the Dashlane notes, in these files:
- `services/backend/.env`
- `services/frontend/.env.local`
- `services/data/.env`

## Build Data

```sh
./scripts/build_data.sh
```

Run this before enabling `tileserver`.

## Run Dev Stack

```sh
./scripts/run.sh
```

`run.sh` uses `docker-compose.dev.yml` for hot reloading in containers:
- backend: `uvicorn --reload`
- frontend: `next dev`

Disable services:

```sh
./scripts/run.sh --disable ollama
./scripts/run.sh --disable tileserver
./scripts/run.sh --disable tileserver,ollama
```

## Run Tests In Docker

```sh
./scripts/test.sh
```

Runs in this fixed order:
- frontend unit
- frontend integration
- frontend e2e
- frontend coverage
- backend unit
- backend integration
- backend e2e
- backend coverage

## Production Images

Service Dockerfiles remain in each submodule and can be used for production image builds/deployments.

## AWS Deployment

AWS deployment scaffold lives in:
- `infra/aws/terraform`
- `infra/aws/README.md`
