# AWS Deployment (Terraform + ECS)

This directory contains a simple, production-oriented starter deployment for:
- frontend (always on)
- backend (always on)
- tileserver (always on)

It also provisions:
- ECS cluster (Fargate)
- ALB listeners on ports `80` (frontend), `8000` (backend), `8080` (tileserver)
- ECR repositories
- S3 bucket for data artifacts
- CloudWatch log groups

## Prerequisites

- Terraform >= 1.5
- AWS credentials configured locally
- Container images already built and pushed (`frontend`, `backend`, `tileserver`)

## Apply

```sh
cd infra/aws/terraform
cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars
terraform init
terraform plan
terraform apply
```

## Deployment Steps

1. Build and push service images:

```sh
# Example only; use your actual account/region/repo names from terraform outputs
aws ecr get-login-password --region <region> | docker login --username AWS --password-stdin <account>.dkr.ecr.<region>.amazonaws.com

docker build -t <frontend-repo>:<tag> services/frontend
docker push <frontend-repo>:<tag>

docker build -t <backend-repo>:<tag> services/backend
docker push <backend-repo>:<tag>

docker build -t <tileserver-repo>:<tag> services/tileserver
docker push <tileserver-repo>:<tag>
```

2. Set image URIs and environment values in `infra/aws/terraform/terraform.tfvars`:
- `frontend_image`
- `backend_image`
- `tileserver_image`
- `frontend_domain`
- `data_version`

3. Deploy/update infrastructure and ECS services:

```sh
cd infra/aws/terraform
terraform init
terraform plan
terraform apply
```

4. Build and publish a data release bundle (from `services/data`) to S3 under a versioned prefix (for example `releases/<data_version>/`).

5. Roll backend + tileserver to the same `data_version`:
- update `data_version` in `terraform.tfvars`
- run `terraform apply` again.

6. Verify health:
- frontend: `http://<alb_dns_name>:80`
- backend: `http://<alb_dns_name>:8000/healthz`
- tileserver: `http://<alb_dns_name>:8080`

## Data Bundle Contract

Backend expects the new data bundle contract in `DATA_DIRECTORY`:
- `manifest.json`
- `feature_meta.json`
- `features_raw_data.parquet`
- `features_bucketed_data.parquet`
- `features_rankings_data.parquet`
- `features_normalised_centred_data.parquet`

This stack sets `DATA_VERSION` on backend/tileserver task definitions.

## Important

This starter keeps infra simple. It assumes runtime images are prepared to access required data at startup.
In the next step, add one of:
- startup S3 sync in backend/tileserver images, or
- shared EFS volume populated by a data release job.
