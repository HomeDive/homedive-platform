# AWS Deploy

Terraform creates:
- ECS/Fargate services
- an ALB
- ECR repositories
- an S3 data bucket
- CloudWatch log groups

Region: `us-east-1`

## Runtime Config

Set non-secret runtime values in `infra/aws/terraform/terraform.tfvars`.

Shared:
- `supabase_url` -> frontend `NEXT_PUBLIC_SUPABASE_URL`, backend `SUPABASE_URL`

Frontend:
- `API_BASE_URL`
- `NEXT_PUBLIC_TILESERVER_URL`
- `ENABLE_MOCK_SEARCH`

Backend:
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

Store secrets in AWS, not Terraform vars. Terraform injects these fixed names into ECS task definitions:

- `/${project_name}/${environment}/frontend/next_public_supabase_publishable_key`
- `/${project_name}/${environment}/frontend/next_public_mapbox_token`
- `/${project_name}/${environment}/backend/gemini_api_key`
- `/${project_name}/${environment}/backend/supabase_key`

## Deploy Flow

1. Copy the example vars file:

```sh
cp infra/aws/terraform/terraform.tfvars.example infra/aws/terraform/terraform.tfvars
```

2. Run:

```sh
infra/aws/scripts/terraform.sh init
```

Run this once per clone/machine, or again if providers/backend config change or `.terraform/` is missing.

3. Run:

```sh
infra/aws/scripts/terraform.sh validate
```

4. Publish the frontend image:

```sh
infra/aws/scripts/publish_image.sh frontend
```

5. Publish the backend image:

```sh
infra/aws/scripts/publish_image.sh backend
```

6. Publish data artifacts:

```sh
infra/aws/scripts/publish_data.sh
```

7. Print the exact `terraform.tfvars` values for the latest frontend image, backend image, and data release:

```sh
infra/aws/scripts/print_tfvars_values.sh
```

Copy the printed values into `frontend_image`, `backend_image`, and `data_version`, then fill in the remaining `# REPLACE ME` values in `terraform.tfvars.example`.

8. Create the required secrets in AWS UI under the exact names listed above.

9. Run:

```sh
infra/aws/scripts/terraform.sh plan
infra/aws/scripts/terraform.sh apply
```

To tear the stack down later:

```sh
infra/aws/scripts/terraform.sh destroy
```

## Verify

- frontend: `http://<alb_dns_name>:80`
- backend: `http://<alb_dns_name>:8000/healthz`
- tileserver: `http://<alb_dns_name>:8080`

```sh
(cd infra/aws/terraform && terraform output alb_dns_name)
```

## Data Artifacts

- `manifest.json`
- `feature_meta.json`
- `features_raw_data.parquet`
- `features_bucketed_data.parquet`
- `features_rankings_data.parquet`
- `features_normalised_centred_data.parquet`
- `constituencies.mbtiles`
