# AWS Deploy

Primary workload region: `eu-west-2`

CloudFront is global. Its viewer certificate for `homedive.co` is looked up in ACM `us-east-1`, because CloudFront requires that region for custom-domain certificates.

For runtime troubleshooting, see [`LOGS.md`](/Users/jack/Repos/HomeDive/homedive-platform/infra/aws/LOGS.md).

## Step 1: Set AWS Shell Environment

Run from the platform repo root:

```sh
export AWS_REGION=eu-west-2
export AWS_PROFILE=homedive
```

Every AWS helper script reads these two variables.

## Step 2: Confirm Manual External Settings

These must exist before deploying:

- Secrets Manager secrets in `eu-west-2`:
  - `/homedive/prod/backend/gemini_api_key`
  - `/homedive/prod/backend/supabase_key`
  - `/homedive/prod/backend/stripe_secret_key`
  - `/homedive/prod/backend/stripe_webhook_secret`
  - `/homedive/prod/backend/origin_secret`
  - `/homedive/prod/backend/otel_exporter_otlp_headers`
- An issued ACM certificate in `us-east-1` covering `homedive.co` and `www.homedive.co`.
- Supabase Auth settings include:
  - `https://homedive.co`
  - `https://homedive.co/auth/callback`
  - `https://homedive.co/auth/confirm`
  - `https://homedive.co/reset-password`
- Stripe production webhook endpoint is:
  - `https://homedive.co/api/stripe/webhook`

Do not put secret values in Terraform state.

## Step 3: Prepare Terraform Values

If `infra/aws/terraform/terraform.tfvars` does not exist yet:

```sh
cp infra/aws/terraform/terraform.tfvars.example infra/aws/terraform/terraform.tfvars
```

Fill static values such as `frontend_domain`, `supabase_url`, and `backend_stripe_price_id`.

Do not add frontend image or ECS values. The frontend deploys to S3/CloudFront. Do not add `frontend_acm_certificate_arn`; Terraform looks up the CloudFront certificate in `us-east-1`.

The S3 buckets and backend ECR repository are Terraform-owned. Publish scripts fail if Terraform has not created their targets.

## Step 4: Initialise And Validate Terraform

```sh
infra/aws/scripts/terraform.sh init
infra/aws/scripts/terraform.sh validate
```

## Step 5: Bootstrap Publish Targets

Create the Terraform-owned S3 buckets and ECR repository before publishing artefacts:

```sh
infra/aws/scripts/terraform.sh apply \
  -target=aws_s3_bucket.frontend_static \
  -target=aws_s3_bucket_public_access_block.frontend_static \
  -target=aws_s3_bucket.data_artifacts \
  -target=aws_s3_bucket_public_access_block.data_artifacts \
  -target=aws_ecr_repository.backend \
  -target=aws_ecr_lifecycle_policy.backend
```

The buckets contain reproducible deploy artefacts only and use `force_destroy = true`.

## Step 6: Publish Data

```sh
infra/aws/scripts/publish_data.sh
```

Copy the printed value into `infra/aws/terraform/terraform.tfvars`:

```hcl
data_version = "c0ad873"
```

This builds `services/data/build`, uploads the data release, uploads the map vector tiles, and prepares the three backend files that are baked into the Lambda image:

- `manifest.json`
- `feature_meta.json`
- `features_data.parquet`

## Step 7: Publish Backend Lambda Image

Run this after Step 6:

```sh
infra/aws/scripts/publish_image.sh backend
```

Copy the printed digest-pinned URI into `infra/aws/terraform/terraform.tfvars`:

```hcl
backend_image = "306570692823.dkr.ecr.eu-west-2.amazonaws.com/homedive-backend@sha256:abc123..."
```

Terraform rejects tag-based values.

## Step 8: Check Values

```sh
infra/aws/scripts/print_tfvars_values.sh
```

Confirm:

- `backend_image` contains `@sha256:`
- `backend_image` uses `eu-west-2`
- `data_version` matches the value printed by `publish_data.sh`

## Step 9: Review Full Terraform Plan

```sh
infra/aws/scripts/terraform.sh plan
```

Before applying, confirm:

- `/api/*` still routes through CloudFront to the backend Lambda origin.
- `/tiles/*` still routes through CloudFront to the data artefacts bucket.
- The backend Lambda uses the current `eu-west-2` digest-pinned image.

## Step 10: Apply Terraform

Only run this after the plan looks right:

```sh
infra/aws/scripts/terraform.sh apply
```

## Step 11: Publish Frontend Static Assets

```sh
infra/aws/scripts/publish_image.sh frontend
```

Despite the historical script name, this builds the Next static export, syncs `services/frontend/out/` to the Terraform-managed frontend S3 bucket, and invalidates CloudFront `/*`.

## Step 12: Verify Outputs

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
- `backend_url` is a Lambda Function URL; production traffic should use CloudFront `/api/*`.
- `tiles_url` is `https://homedive.co/tiles/{z}/{x}/{y}.pbf`.
- `cloudfront_domain_name` remains the existing Namecheap DNS target.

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
- Map vector tiles load from `/tiles/{z}/{x}/{y}.pbf`

## Destroy

```sh
infra/aws/scripts/terraform.sh destroy
```

This removes the Terraform-managed runtime stack. It does not remove external DNS records at Namecheap or manually managed secret values.
