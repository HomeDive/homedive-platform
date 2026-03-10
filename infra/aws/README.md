# AWS Deploy

This stack deploys:
- `frontend`
- `backend`
- `tileserver`

Terraform creates:
- ECS/Fargate
- ALB
- ECR repos
- S3 data bucket
- CloudWatch log groups

Use `us-east-1`.

## How to Deploy

1. Copy the example vars file:

```sh
cp infra/aws/terraform/terraform.tfvars.example infra/aws/terraform/terraform.tfvars
```

2. Edit `infra/aws/terraform/terraform.tfvars` and ensure the following values are set:

```hcl
aws_region = "us-east-1"
project_name = "homedive"
environment = "prod"
frontend_domain = "https://homedive.co"
```
These values will be populated in the following steps:
- `frontend_image`
- `backend_image`
- `data_version`

3. Run `infra/aws/scripts/terraform.sh init`.

You usually do this once per clone/machine, not for every release.
Run it again only if providers/backend config change, `.terraform/` is removed, or you are on a fresh machine.

4. Run `infra/aws/scripts/terraform.sh validate`.

5. Run `infra/aws/scripts/publish_image.sh frontend`.

Copy the printed image URI into `frontend_image`.

6. Run `infra/aws/scripts/publish_image.sh backend`.

Copy the printed image URI into `backend_image`.

7. Leave `tileserver_image` as the Docker Hub image unless you intentionally want to mirror it into ECR.

Default:

```hcl
tileserver_image = "maptiler/tileserver-gl:latest"
```

8. Run `infra/aws/scripts/publish_data.sh`.

Copy the printed manifest `release_version` into `data_version`.

9. Run:

```sh
infra/aws/scripts/terraform.sh plan
infra/aws/scripts/terraform.sh apply
```

10. Verify:
- frontend: `http://<alb_dns_name>:80`
- backend: `http://<alb_dns_name>:8000/healthz`
- tileserver: `http://<alb_dns_name>:8080`

Get the ALB DNS name with:

```sh
cd infra/aws/terraform
terraform output alb_dns_name
```

## Where Values Come From

- `frontend_image`: output of `infra/aws/scripts/publish_image.sh frontend`
- `backend_image`: output of `infra/aws/scripts/publish_image.sh backend`
- `tileserver_image`: use `maptiler/tileserver-gl:latest` unless you choose to mirror it into ECR
- `data_version`: the `release_version` written into `manifest.json`, printed by `infra/aws/scripts/publish_data.sh`

## Terraform Commands

- `init`: prepare Terraform locally; does not change AWS
- `validate`: check config; does not change AWS
- `plan`: show proposed AWS changes
- `apply`: perform AWS changes

The data release synced to S3 must contain:
- `manifest.json`
- `feature_meta.json`
- `features_raw_data.parquet`
- `features_bucketed_data.parquet`
- `features_rankings_data.parquet`
- `features_normalised_centred_data.parquet`
- `constituencies.mbtiles`

`infra/aws/scripts/publish_data.sh` sets `DATA_VERSION` for the data build, verifies that `manifest.json` contains the same `release_version`, and uploads to `releases/<release_version>/`.
