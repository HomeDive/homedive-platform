# AWS Deploy

Region: `us-east-1`

For runtime troubleshooting, see [`LOGS.md`](/Users/jack/Repos/HomeDive/homedive-platform/infra/aws/LOGS.md).

## 1. Set environment variables

```sh
export AWS_REGION=us-east-1
export AWS_PROFILE=...       # your AWS CLI profile
```

`IMAGE_TAG` and `DATA_VERSION` default to the current short git SHA. Set them explicitly to override.

## 2. Create secrets in AWS Secrets Manager

Create the following secrets before running Terraform. Replace `homedive` and `prod` if you changed `project_name` or `environment`.

- `/homedive/prod/frontend/next_public_supabase_publishable_key`
- `/homedive/prod/frontend/next_public_mapbox_token`
- `/homedive/prod/backend/gemini_api_key`
- `/homedive/prod/backend/supabase_key`
- `/homedive/prod/backend/stripe_secret_key`
- `/homedive/prod/backend/stripe_webhook_secret`
- `/homedive/prod/backend/otel_exporter_otlp_headers`

## 3. Copy and fill in `terraform.tfvars`

```sh
cp infra/aws/terraform/terraform.tfvars.example infra/aws/terraform/terraform.tfvars
```

Most values in the example file are ready to use. Four values are marked `# REPLACE ME` — you'll fill these in at step 5.

## 4. Publish images and data

```sh
infra/aws/scripts/publish_image.sh frontend
infra/aws/scripts/publish_image.sh backend
infra/aws/scripts/publish_data.sh
```

Each script creates its ECR repo / S3 bucket if it doesn't exist yet.

## 5. Get the `# REPLACE ME` values

```sh
infra/aws/scripts/print_tfvars_values.sh
```

This prints the four values you need:

| Variable | Where it comes from |
|---|---|
| `frontend_acm_certificate_arn` | Looks up the issued ACM certificate matching your `frontend_domain` |
| `frontend_image` | Latest tagged image in the `frontend` ECR repo |
| `backend_image` | Latest tagged image in the `backend` ECR repo |
| `data_version` | Latest release uploaded to the data S3 bucket |

Copy the printed values into `infra/aws/terraform/terraform.tfvars`.

## 6. Deploy

```sh
infra/aws/scripts/terraform.sh init
infra/aws/scripts/terraform.sh validate
infra/aws/scripts/terraform.sh plan
infra/aws/scripts/terraform.sh apply
```

## 7. Point DNS at the ALB (first deploy only)

```sh
cd infra/aws/terraform
terraform output -raw alb_dns_name
```

Set your apex DNS record for `homedive.co` to that value using your DNS provider's ALIAS or equivalent record type. The ACM certificate must be in `us-east-1`. The ALB hostname is stable across deploys — you only need to do this once unless you destroy and recreate the stack.

## 8. Verify

```sh
cd infra/aws/terraform
terraform output frontend_url      # public
terraform output backend_url       # private
terraform output tileserver_url    # private
terraform output redis_url         # private
terraform output tiles_proxy_url   # public same-origin tile path
```

## Destroy

```sh
infra/aws/scripts/terraform.sh destroy
```

This removes the runtime stack. It does not remove the shared ECR repositories or data bucket.
