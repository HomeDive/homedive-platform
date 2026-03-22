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

## Stripe Sandbox Dev Flow

Use a Stripe `Sandbox` for local subscription development and keep `Live` for production.

Set these in `services/backend/.env`:
- `STRIPE_SECRET_KEY=sk_test_...` from the sandbox
- `STRIPE_PRICE_ID=price_...` from the sandbox

The frontend does not need Stripe secrets. It only needs `API_BASE_URL` in `services/frontend/.env.local`.

Create the webhook destination in the sandbox Workbench with the path `/api/stripe/webhook`, then run:

```sh
stripe listen --api-key <sandbox-sk_test_key> --load-from-webhooks-api --forward-to localhost:3000
```

`--load-from-webhooks-api` reuses the event subscriptions and path from the Stripe Workbench webhook, so with HomeDive it forwards to `http://localhost:3000/api/stripe/webhook`.

Copy the `whsec_...` printed by `stripe listen` into `services/backend/.env` as `STRIPE_WEBHOOK_SECRET`, then restart the backend.

## Run Tests In Docker

```sh
./scripts/test.sh
```

This inspects local working-tree changes across the platform and service repos and only runs the relevant checks.

To run the full frontend and backend suite:

```sh
./scripts/test.sh --all
```

The full suite runs in this fixed order:
- frontend unit
- frontend integration
- frontend e2e
- frontend coverage
- backend unit
- backend integration
- backend e2e
- backend coverage
- data lint
- data format

`./scripts/test.sh --changed` remains available as an explicit alias for the default changed-only mode. The shared pre-commit hook also uses the changed-only path, but stays staged-only and falls back to the full suite when shared test infrastructure or service-level test configuration changes. Data repo Python changes now trigger conditional Ruff lint and format checks as well.

## Production Images

Service Dockerfiles remain in each submodule and can be used for production image builds/deployments.

## AWS Deployment

AWS deployment scaffold lives in:
- `infra/aws/terraform`
- `infra/aws/README.md`
