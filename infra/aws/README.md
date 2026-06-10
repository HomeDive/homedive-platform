# AWS Deploy

Region: `us-east-1`

For runtime troubleshooting, see [`LOGS.md`](/Users/jack/Repos/HomeDive/homedive-platform/infra/aws/LOGS.md).

## Step 1: Set AWS Shell Environment

Run from the platform repo root:

```sh
export AWS_REGION=us-east-1
export AWS_PROFILE=homedive
```

Why: every AWS helper script reads these two variables.

## Step 2: Confirm Secrets Exist

These Secrets Manager secrets must exist before Terraform runs:

- `/homedive/prod/backend/gemini_api_key`
- `/homedive/prod/backend/supabase_key`
- `/homedive/prod/backend/stripe_secret_key`
- `/homedive/prod/backend/stripe_webhook_secret`
- `/homedive/prod/backend/otel_exporter_otlp_headers`

Why: the backend Lambda reads secret values from Secrets Manager at cold start. Terraform passes secret names, not secret values.

## Step 3: Create `terraform.tfvars` If Needed

If `infra/aws/terraform/terraform.tfvars` does not exist yet:

```sh
cp infra/aws/terraform/terraform.tfvars.example infra/aws/terraform/terraform.tfvars
```

Then open `infra/aws/terraform/terraform.tfvars` and fill the normal static values such as subnet IDs, frontend domain, Supabase URL, and Stripe price ID.

Why: Terraform reads deployment configuration from this file.

## Step 4: Publish Data

Run:

```sh
infra/aws/scripts/publish_data.sh
```

The script prints a data version at the end, for example:

```text
c0ad873
```

Copy that exact value into `infra/aws/terraform/terraform.tfvars`:

```hcl
data_version = "c0ad873"
```

Why: this builds `services/data/build`, uploads the S3 data release, uploads PMTiles for the frontend map, and prepares the three backend files that are baked into the Lambda image:

- `manifest.json`
- `feature_meta.json`
- `features_data.parquet`

## Step 5: Publish Backend Lambda Image

Run this after Step 4:

```sh
infra/aws/scripts/publish_image.sh backend
```

The script prints a digest-pinned backend image URI at the end, for example:

```text
306570692823.dkr.ecr.us-east-1.amazonaws.com/homedive-backend@sha256:abc123...
```

Copy that exact value into `infra/aws/terraform/terraform.tfvars`:

```hcl
backend_image = "306570692823.dkr.ecr.us-east-1.amazonaws.com/homedive-backend@sha256:abc123..."
```

Why: the backend now runs on Lambda from a container image. The backend image must be digest-pinned, and Terraform rejects tag-based values such as `:latest` or `:707397a`.

## Step 6: Publish Frontend Image

Run:

```sh
infra/aws/scripts/publish_image.sh frontend
```

The script prints a frontend image URI at the end, for example:

```text
306570692823.dkr.ecr.us-east-1.amazonaws.com/homedive-frontend:2b5f43a
```

Copy that exact value into `infra/aws/terraform/terraform.tfvars`:

```hcl
frontend_image = "306570692823.dkr.ecr.us-east-1.amazonaws.com/homedive-frontend:2b5f43a"
```

Why: the frontend still runs on ECS in this phase. Its server-side API routes call the IAM-protected backend Lambda URL.

## Step 7: Check The Values Terraform Will Use

Run:

```sh
infra/aws/scripts/print_tfvars_values.sh
```

Compare the printed values with `infra/aws/terraform/terraform.tfvars`.

At minimum, confirm:

- `backend_image` contains `@sha256:`
- `frontend_image` points at the image you just published
- `data_version` matches the value printed by `publish_data.sh`
- `frontend_acm_certificate_arn` is populated

Why: this catches the common mistake of applying Terraform with an old image or data release.

## Step 8: Initialise And Validate Terraform

Run:

```sh
infra/aws/scripts/terraform.sh init
infra/aws/scripts/terraform.sh validate
```

Why: this verifies Terraform can load providers and parse the configuration before planning production changes.

## Step 9: Review The Terraform Plan

Run:

```sh
infra/aws/scripts/terraform.sh plan
```

Read the plan before applying.

Expected backend changes in this migration:

- create backend Lambda function
- create backend Lambda Function URL with `AWS_IAM` auth
- create Lambda IAM/log/secrets permissions
- update frontend ECS `API_BASE_URL` to the Lambda Function URL
- remove backend ECS service
- remove backend ECS task definition
- remove backend ECS CloudWatch log group
- remove backend service discovery and internal namespace
- remove backend runtime S3 data sync permissions

Why: this is the point where you confirm Terraform is doing the intended backend migration before anything is changed.

## Step 10: Apply Terraform

Only run this after the plan looks right:

```sh
infra/aws/scripts/terraform.sh apply
```

Why: this makes the production infrastructure change.

## Step 11: Verify Outputs

Run:

```sh
cd infra/aws/terraform
terraform output frontend_url
terraform output backend_url
terraform output tiles_proxy_url
cd ../../..
```

Expected:

- `frontend_url` is public.
- `backend_url` is an IAM-protected Lambda Function URL.
- `tiles_proxy_url` is still the frontend same-origin tile path.

Plain `curl` to `backend_url` should fail because the Function URL requires IAM-signed requests.

Why: production traffic should go browser -> frontend ECS route handler -> signed backend Lambda request.

## Destroy

```sh
infra/aws/scripts/terraform.sh destroy
```

This removes the runtime stack. It does not remove the shared ECR repositories or data bucket.
