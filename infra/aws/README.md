# AWS Deploy

This stack deploys:
- `frontend`
- `backend`
- `tileserver`

Terraform creates:
- ECS/Fargate services
- an ALB
- ECR repositories
- an S3 data bucket
- CloudWatch log groups

Region: `us-east-1`

## Inputs

Copy the example vars file:

```sh
cp infra/aws/terraform/terraform.tfvars.example infra/aws/terraform/terraform.tfvars
```

Then fill in the values marked `# REPLACE ME` in [`infra/aws/terraform/terraform.tfvars.example`](/Users/jack/Repos/HomeDive/homedive-platform/infra/aws/terraform/terraform.tfvars.example).

## Runtime Config

Non-secret runtime config lives in Terraform / `terraform.tfvars`.

Shared non-secret values:
- `supabase_url` -> frontend `NEXT_PUBLIC_SUPABASE_URL`, backend `SUPABASE_URL`

Frontend non-secret values:
- `API_BASE_URL`
- `NEXT_PUBLIC_TILESERVER_URL`
- `ENABLE_MOCK_SEARCH`

Backend non-secret values:
- `LLM_PROVIDER`
- `OLLAMA_BASE_URL`
- `OLLAMA_MODEL`
- `GEMINI_MODEL`
- `FRONTEND_DOMAIN`
- `SUPABASE_AUTH_ENABLED`
- `DATABASE_DEV_OR_PROD`
- `DATA_DIRECTORY`
- `DATA_VERSION`
- `LOG_LEVEL`

Secrets are not stored in Terraform vars. Terraform references fixed secret names and injects them into ECS task definitions through `secrets`.

Required secret names:
- `/${project_name}/${environment}/frontend/next_public_supabase_publishable_key`
- `/${project_name}/${environment}/frontend/next_public_mapbox_token`
- `/${project_name}/${environment}/backend/gemini_api_key`
- `/${project_name}/${environment}/backend/supabase_key`

For `project_name = "homedive"` and `environment = "prod"`, create these in AWS UI:
- `/homedive/prod/frontend/next_public_supabase_publishable_key`
- `/homedive/prod/frontend/next_public_mapbox_token`
- `/homedive/prod/backend/gemini_api_key`
- `/homedive/prod/backend/supabase_key`

## Deploy Flow

1. Run:

```sh
infra/aws/scripts/terraform.sh init
```

Run this once per clone/machine, or again if providers/backend config change or `.terraform/` is missing.

2. Run:

```sh
infra/aws/scripts/terraform.sh validate
```

3. Publish the frontend image:

```sh
infra/aws/scripts/publish_image.sh frontend
```

Copy the printed image URI into `frontend_image`.

4. Publish the backend image:

```sh
infra/aws/scripts/publish_image.sh backend
```

Copy the printed image URI into `backend_image`.

5. Publish data artifacts:

```sh
infra/aws/scripts/publish_data.sh
```

Copy the printed manifest `release_version` into `data_version`.

6. Create the required secrets in AWS UI under the exact names listed above.

7. Run:

```sh
infra/aws/scripts/terraform.sh plan
infra/aws/scripts/terraform.sh apply
```

## Verify

- frontend: `http://<alb_dns_name>:80`
- backend: `http://<alb_dns_name>:8000/healthz`
- tileserver: `http://<alb_dns_name>:8080`

Get the ALB DNS name with:

```sh
cd infra/aws/terraform
terraform output alb_dns_name
```

## Value Sources

- `frontend_image`: output of `infra/aws/scripts/publish_image.sh frontend`
- `backend_image`: output of `infra/aws/scripts/publish_image.sh backend`
- `tileserver_image`: default Docker Hub image unless intentionally overridden
- `data_version`: `release_version` from `manifest.json`, printed by `infra/aws/scripts/publish_data.sh`
- secret values: entered in AWS UI under the fixed names above

## Data Artifacts

The uploaded data release must contain:
- `manifest.json`
- `feature_meta.json`
- `features_raw_data.parquet`
- `features_bucketed_data.parquet`
- `features_rankings_data.parquet`
- `features_normalised_centred_data.parquet`
- `constituencies.mbtiles`

`infra/aws/scripts/publish_data.sh` sets `DATA_VERSION` for the data build, verifies that `manifest.json` contains the same `release_version`, and uploads to `releases/<release_version>/`.
