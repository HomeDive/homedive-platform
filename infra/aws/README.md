# AWS Deploy

Region: `us-east-1`

For runtime troubleshooting, see [`LOGS.md`](/Users/jack/Repos/HomeDive/homedive-platform/infra/aws/LOGS.md).

## Shape

- `frontend` is public behind one ALB
- `backend`, `tileserver`, and `redis` are private ECS services reached over ECS service discovery
- TLS terminates at the ALB with your ACM certificate
- ECR repositories and the data bucket are bootstrap resources handled by the publish scripts, not by the main Terraform stack

## Terraform Vars

Start from `infra/aws/terraform/terraform.tfvars.example`.

All runtime values are listed explicitly there. Leave `frontend_api_base_url` and `frontend_tileserver_internal_base_url` blank unless you need to override the default private ECS service-discovery URLs.
Set `backend_search_cache_url` to the private Redis service URL for the active stack, for example `redis://redis.homedive-prod.internal:6379/0` for the default `homedive` / `prod` deployment.
Set `frontend_enable_telemetry=true` together with `frontend_posthog_token`, `frontend_posthog_host`, `frontend_grafana_faro_url`, and `frontend_grafana_faro_app_name` to enable frontend product analytics and Grafana Faro.
Set `backend_enable_telemetry=true` together with `backend_otel_service_name` and `backend_otel_exporter_otlp_endpoint` to enable backend OpenTelemetry export. When OTLP export is enabled, Terraform reads `OTEL_EXPORTER_OTLP_HEADERS` from the fixed Secrets Manager secret `/${project_name}/${environment}/backend/otel_exporter_otlp_headers`.

The ACM certificate must be in `us-east-1`. Point `homedive.co` at the ALB from your existing DNS provider after `apply`.

Get the live ALB hostname with:

```sh
cd infra/aws/terraform
terraform output -raw alb_dns_name
```

Set your apex DNS record for `homedive.co` to that value using your DNS provider's ALIAS or equivalent apex record type.

## Secrets

Create these in AWS Secrets Manager before `apply`:

- `/${project_name}/${environment}/frontend/next_public_supabase_publishable_key`
- `/${project_name}/${environment}/frontend/next_public_mapbox_token`
- `/${project_name}/${environment}/backend/gemini_api_key`
- `/${project_name}/${environment}/backend/supabase_key`
- `/${project_name}/${environment}/backend/stripe_secret_key`
- `/${project_name}/${environment}/backend/stripe_webhook_secret`
- `/${project_name}/${environment}/backend/otel_exporter_otlp_headers`

Set `backend_stripe_price_id` in `terraform.tfvars` to the recurring Stripe Price ID for HomeDive+.

## Deploy

```sh
cp infra/aws/terraform/terraform.tfvars.example infra/aws/terraform/terraform.tfvars

export AWS_REGION=...
export AWS_PROFILE=...
export IMAGE_TAG=...
export DATA_VERSION=...

infra/aws/scripts/terraform.sh init
infra/aws/scripts/terraform.sh validate

infra/aws/scripts/publish_image.sh frontend
infra/aws/scripts/publish_image.sh backend
infra/aws/scripts/publish_data.sh

infra/aws/scripts/print_tfvars_values.sh
```

Copy the printed `frontend_acm_certificate_arn`, `frontend_image`, `backend_image`, and `data_version` values into `infra/aws/terraform/terraform.tfvars`, then run:

```sh
infra/aws/scripts/terraform.sh plan
infra/aws/scripts/terraform.sh apply
```

`publish_image.sh` creates the ECR repo if needed. `publish_data.sh` creates the data bucket if needed.

## Verify

```sh
cd infra/aws/terraform
terraform output frontend_url
terraform output backend_url
terraform output tileserver_url
terraform output redis_url
terraform output tiles_proxy_url
```

- `frontend_url` is public
- `backend_url` is private
- `tileserver_url` is private
- `redis_url` is private
- `tiles_proxy_url` is the public same-origin tile path used by the frontend

## Destroy

```sh
infra/aws/scripts/terraform.sh destroy
```

This removes the runtime stack. It does not remove the shared ECR repositories or data bucket.
