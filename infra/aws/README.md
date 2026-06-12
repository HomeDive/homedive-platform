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

## Step 2: Confirm Manual External Settings

These must be done outside the coding editor before deploying this migration:

- Create the Secrets Manager secret `/homedive/prod/backend/origin_secret` with a long random string value, for example from `openssl rand -base64 48`.
- Confirm these existing Secrets Manager secrets still exist:
  - `/homedive/prod/backend/gemini_api_key`
  - `/homedive/prod/backend/supabase_key`
  - `/homedive/prod/backend/stripe_secret_key`
  - `/homedive/prod/backend/stripe_webhook_secret`
  - `/homedive/prod/backend/otel_exporter_otlp_headers`
- Ensure the ACM certificate in `us-east-1` covers both `homedive.co` and `www.homedive.co`.
- In Supabase Auth settings, confirm the site URL and redirect URLs include:
  - `https://homedive.co`
  - `https://homedive.co/auth/callback`
  - `https://homedive.co/auth/confirm`
  - `https://homedive.co/reset-password`
- In Stripe, update the production webhook endpoint URL to:
  - `https://homedive.co/api/stripe/webhook`

Why: Terraform and Lambda depend on these values, and Stripe/Supabase need to call back to the new CloudFront domain.

## Step 3: Create `terraform.tfvars` If Needed

If `infra/aws/terraform/terraform.tfvars` does not exist yet:

```sh
cp infra/aws/terraform/terraform.tfvars.example infra/aws/terraform/terraform.tfvars
```

Then open `infra/aws/terraform/terraform.tfvars` and fill the static values such as frontend domain, ACM certificate ARN, Supabase URL, and Stripe price ID.

Remove any old frontend ECS values such as `frontend_image`, `frontend_desired_count`, `frontend_cpu`, `frontend_memory`, `frontend_api_base_url`, `frontend_enable_mock_search`, and `public_subnet_ids`.

Why: the frontend now deploys to S3/CloudFront, not ECS.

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

If CloudFront already exists, this also invalidates `/tiles/*`.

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

Why: the backend runs on Lambda from a container image. The backend image must be digest-pinned, and Terraform rejects tag-based values such as `:latest` or `:707397a`.

## Step 6: Check The Values Terraform Will Use

Run:

```sh
infra/aws/scripts/print_tfvars_values.sh
```

Compare the printed values with `infra/aws/terraform/terraform.tfvars`.

At minimum, confirm:

- `backend_image` contains `@sha256:`
- `data_version` matches the value printed by `publish_data.sh`
- `frontend_acm_certificate_arn` is populated

Why: this catches the common mistake of applying Terraform with an old image, data release, or certificate.

## Step 7: Initialise And Validate Terraform

Run:

```sh
infra/aws/scripts/terraform.sh init
infra/aws/scripts/terraform.sh validate
```

Why: this verifies Terraform can load providers and parse the configuration before planning production changes.

## Step 8: Review The Terraform Plan

Run:

```sh
infra/aws/scripts/terraform.sh plan
```

Read the plan before applying.

Expected changes in this migration:

- create a private frontend S3 bucket
- create a CloudFront distribution for frontend, `/api/*`, and `/tiles/*`
- update the backend Lambda Function URL to public `NONE` auth
- add the CloudFront origin-secret header to backend origin requests
- pass `ORIGIN_SECRET_SECRET_NAME` to Lambda
- remove frontend ECS service/task/log/IAM resources
- remove frontend ECR lifecycle management
- remove ALB/listener/target-group/security-group resources if nothing else uses them

Why: this is the point where you confirm Terraform is doing the intended static frontend migration before anything is changed.

## Step 9: Apply Terraform

Only run this after the plan looks right:

```sh
infra/aws/scripts/terraform.sh apply
```

Why: this creates the S3/CloudFront frontend path and updates the backend Lambda URL/public origin setup.

## Step 10: Publish Frontend Static Assets

Run this after Step 9:

```sh
infra/aws/scripts/publish_image.sh frontend
```

Despite the historical script name, this now builds the Next static export, syncs `services/frontend/out/` to the Terraform-managed frontend S3 bucket, and invalidates CloudFront `/*`.

Why: the frontend no longer publishes an ECR image.

## Step 11: Verify Outputs

Run:

```sh
cd infra/aws/terraform
terraform output frontend_url
terraform output backend_url
terraform output tiles_url
terraform output cloudfront_distribution_id
terraform output cloudfront_domain_name
cd ../../..
```

Expected:

- `frontend_url` is `https://homedive.co`.
- `backend_url` is a public Lambda Function URL, but direct calls should fail without the CloudFront origin secret.
- `tiles_url` is `https://homedive.co/tiles/constituencies.pmtiles`.
- `cloudfront_domain_name` is the DNS target for `homedive.co`.

Why: production traffic should go browser -> CloudFront -> S3/Lambda/S3 origins.

## Step 12: Update DNS

Point `homedive.co` and `www.homedive.co` at the CloudFront distribution using the distribution domain name from Step 11.

Why: CloudFront is now the only public frontend/API/tiles entry point.

## Step 13: Verify Production

Verify:

- `https://homedive.co/` loads
- `https://www.homedive.co/` redirects to `https://homedive.co/`
- direct refresh on `https://homedive.co/search/<real-search-id>` loads
- `/api/healthz` works through CloudFront
- anonymous search and quota flow works
- logged-in search works
- saved/likes/profile flows work
- Supabase login/signup/callback works
- reset password works
- Stripe checkout and portal work
- Stripe webhook test event succeeds
- PMTiles load from `/tiles/constituencies.pmtiles`

## Destroy

```sh
infra/aws/scripts/terraform.sh destroy
```

This removes the runtime stack. It does not remove the shared backend ECR repository or data bucket.
