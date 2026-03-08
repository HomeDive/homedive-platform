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

## Production Images

Service Dockerfiles remain in each submodule and can be used for production image builds/deployments.

## AWS Deployment

AWS deployment scaffold lives in:
- `infra/aws/terraform`
- `infra/aws/README.md`
