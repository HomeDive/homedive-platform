# AWS Deploy

Terraform creates:
- ECS/Fargate services for `frontend`, `backend`, and `tileserver`
- one ALB
- ECR repositories for `frontend` and `backend`
- one S3 bucket for data artefacts
- CloudWatch log groups

Region: `us-east-1`

## Runtime Config

Set non-secret runtime values in `infra/aws/terraform/terraform.tfvars`.

Shared:
- `frontend_domain`
- `supabase_url`
- `data_version`
- `frontend_image`
- `backend_image`

Frontend:
- `frontend_api_base_url`
- `frontend_next_public_tileserver_url`
- `frontend_enable_mock_search`

Backend:
- `backend_llm_provider`
- `backend_ollama_base_url`
- `backend_ollama_model`
- `backend_gemini_model`
- `backend_supabase_auth_enabled`
- `backend_database_dev_or_prod`
- `backend_log_level`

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
infra/aws/scripts/terraform.sh validate
```

3. Publish the frontend image:

```sh
infra/aws/scripts/publish_image.sh frontend
```

4. Publish the backend image:

```sh
infra/aws/scripts/publish_image.sh backend
```

5. Publish data artefacts:

```sh
infra/aws/scripts/publish_data.sh
```

6. Print the latest values for `frontend_image`, `backend_image`, and `data_version`:

```sh
infra/aws/scripts/print_tfvars_values.sh
```

Copy those into `infra/aws/terraform/terraform.tfvars`.

7. Create the required secrets in AWS under the exact names listed above.

8. Apply Terraform:

```sh
infra/aws/scripts/terraform.sh plan
infra/aws/scripts/terraform.sh apply
```

To tear the stack down later:

```sh
infra/aws/scripts/terraform.sh destroy
```

## Verify

Print the service URLs:

```sh
cd infra/aws/terraform
terraform output alb_dns_name
terraform output frontend_url
terraform output backend_url
terraform output tileserver_url
```

These outputs follow your configured public URLs when you set them. If you leave them blank, the defaults are:
- frontend: `http://<alb_dns_name>`
- backend: `http://<alb_dns_name>:8000/healthz`
- tileserver: `http://<alb_dns_name>:8080`

## Notes

- This keeps the original Fargate deployment model.
- The default task sizes are intentionally lean to keep costs closer to a Render-sized deployment:
  - frontend: `256 CPU / 512 MB`
  - backend: `512 CPU / 1024 MB`
  - tileserver: `256 CPU / 512 MB`
- If a service is unstable or memory-bound, increase that service’s CPU or memory variable rather than changing the overall architecture.
- `frontend` and `backend` images are still built locally and pushed to ECR before `terraform apply`.
