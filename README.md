# HomeDive Platform

HomeDive Platform orchestrates local development, testing, and deployment entry points for the HomeDive stack. The application code lives in the submodules under `services/`; this repo is the source of truth for the supported containerised workflow.

## Repos and services

- `services/backend` - FastAPI backend
- `services/frontend` - Next.js frontend
- `services/data` - batch data build pipeline
- Runtime containers started by `./scripts/run.sh`: `backend`, `frontend`

## Requirements

- Docker with Compose support
- Git with submodules enabled
- Local env values from Dashlane

## Setup

```sh
./scripts/setup.sh
```

This script:

- syncs and initialises submodules
- installs the shared pre-commit hook in this repo and the submodules
- creates missing env files from each repo's `.env.example`
- builds the Docker images

Populate the generated env files with the required values from Dashlane:

- `services/backend/.env`
- `services/frontend/.env.local`
- `services/data/.env`

## Local development

Build the data artefacts before starting the full stack:

```sh
./scripts/build_data.sh
```

This writes the generated files into `services/data/build/`, including the `tiles/` vector tile directory, which is required by the frontend map.

Start the development stack with:

```sh
./scripts/run.sh
```

`next dev` cannot serve `/search/<id>/`, because search ids are created at runtime
and production serves those paths by rewriting them in CloudFront. To validate the
search results page and its map locally, build the frontend export and serve it the
way CloudFront does:

```sh
cd services/frontend && npm run build && cd -
node scripts/serve-static.mjs
```

Default local endpoints:

- frontend: `http://localhost:3000`
- backend: `http://localhost:8000`

Disable services when needed:

```sh
./scripts/run.sh --disable backend
```

The local frontend calls the backend through `NEXT_PUBLIC_API_BASE_URL`, which defaults to `http://localhost:8000` when `./scripts/run.sh` starts the full stack. When the backend container is disabled, set `FRONTEND_API_BASE_URL` explicitly before invoking `./scripts/run.sh` so it points at the host-accessible backend URL.

## Tests

```sh
./scripts/test.sh
```

This runs the relevant checks for local changes across the platform and service repos.

Run the full suite with:

```sh
./scripts/test.sh --all
```

The shared pre-commit hook uses the changed-only path and must be allowed to finish.

## Updating submodules

```sh
./scripts/pull.sh
```

This updates each clean submodule to the latest `main` and skips any submodule with local changes or untracked files.

## Stripe sandbox

For local subscription development, use a Stripe Sandbox and set these values in `services/backend/.env`:

- `STRIPE_SECRET_KEY`
- `STRIPE_PRICE_ID`

The frontend only needs `NEXT_PUBLIC_API_BASE_URL` in `services/frontend/.env.local` if the backend is not available at `http://localhost:8000`.

Create a sandbox webhook destination in Stripe Workbench for `/api/stripe/webhook`, then run:

```sh
stripe listen --api-key <sandbox-sk_test_key> --load-from-webhooks-api --forward-to localhost:3000
```

Copy the printed `whsec_...` value into `services/backend/.env` as `STRIPE_WEBHOOK_SECRET`, then restart the backend.

## AWS deployment

AWS deployment lives under:

- `infra/aws/terraform`
- `infra/aws/README.md`
