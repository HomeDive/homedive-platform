# HomeDive Platform

This repository runs the full HomeDive platform using Docker Compose.

`services/` contains git submodules for:
- `homedive-backend`
- `homedive-frontend`
- `homedive-data`

## Setup

```sh
./scripts/setup.sh
```

## Run All Services

```sh
./scripts/run.sh
```

`run.sh` does not run the data builder service.

## Build Data

```sh
./scripts/build_data.sh
```

## Disable Specific Services

Disable one service:

```sh
./scripts/run.sh --disable data
```

Disable multiple services:

```sh
./scripts/run.sh --disable data,tileserver
./scripts/run.sh --disable data --disable tileserver
```

Available service names:
- `backend`
- `frontend`
- `tileserver`
- `ollama`

## Run Hybrid (Docker + Local)

Use `run.sh` to run a mixed stack from one script:
- Containerized services run via Docker Compose unless disabled.
- Selected services can run locally from source.

Run backend locally, keep others containerized:

```sh
./scripts/run.sh --disable backend --local backend
```

Run backend + frontend locally:

```sh
./scripts/run.sh \
  --disable backend,frontend \
  --local backend,frontend
```

Important rule:
- If a service is passed to `--local`, it must also be passed to `--disable`.
- The script will error if a service is configured for both Docker and local run.

## Ollama Model Pull

After `ollama` is running, pull the backend model:

```sh
docker compose exec ollama ollama pull llama3.2:3b
```
