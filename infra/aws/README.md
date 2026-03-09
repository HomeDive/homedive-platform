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
- Use `us-east-1` consistently for AWS CLI, Docker image tags, and Terraform variables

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

docker build --platform linux/amd64 -t <frontend-repo>:<tag> services/frontend
docker push <frontend-repo>:<tag>

docker build --platform linux/amd64 -t <backend-repo>:<tag> services/backend
docker push <backend-repo>:<tag>

docker pull --platform linux/amd64 maptiler/tileserver-gl:latest
docker tag maptiler/tileserver-gl:latest <tileserver-repo>:<tag>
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
- `constituencies.mbtiles`

This stack sets `DATA_VERSION` on backend/tileserver task definitions.
At task startup, ECS runs an `aws-cli` sidecar that syncs `s3://<data bucket>/releases/<data_version>/`
into a shared task volume before the backend or tileserver container starts.

## Important

This starter keeps infra simple. It uses the default VPC and public subnets, and exposes the ALB directly on
ports `80`, `8000`, and `8080`. It is suitable as a starter deployment, not a hardened production setup.
