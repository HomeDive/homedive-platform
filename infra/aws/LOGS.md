# AWS Logs

Region: `us-east-1`

## Log Groups

- frontend: `/ecs/homedive-prod/frontend`
- backend: `/ecs/homedive-prod/backend`
- tileserver: `/ecs/homedive-prod/tileserver`

## Tail Logs

```sh
AWS_PROFILE=homedive aws logs tail /ecs/homedive-prod/frontend \
  --region us-east-1 \
  --follow
```

```sh
AWS_PROFILE=homedive aws logs tail /ecs/homedive-prod/backend \
  --region us-east-1 \
  --follow
```

```sh
AWS_PROFILE=homedive aws logs tail /ecs/homedive-prod/tileserver \
  --region us-east-1 \
  --follow
```

## Inspect One Stream

List recent streams:

```sh
AWS_PROFILE=homedive aws logs describe-log-streams \
  --log-group-name /ecs/homedive-prod/backend \
  --region us-east-1 \
  --order-by LastEventTime \
  --descending \
  --max-items 5
```

Read one stream:

```sh
AWS_PROFILE=homedive aws logs get-log-events \
  --log-group-name /ecs/homedive-prod/backend \
  --log-stream-name ecs/backend/<task-id> \
  --region us-east-1 \
  --limit 100
```

## Match Logs To Tasks

List tasks for a service:

```sh
AWS_PROFILE=homedive aws ecs list-tasks \
  --cluster homedive-prod-cluster \
  --service-name homedive-prod-backend \
  --region us-east-1
```

Then match the ECS task ID to the log stream suffix, for example:

- task: `.../a1be33e5da3846ea813675893868b789`
- stream: `ecs/backend/a1be33e5da3846ea813675893868b789`

## Service Status

```sh
AWS_PROFILE=homedive aws ecs describe-services \
  --cluster homedive-prod-cluster \
  --services homedive-prod-frontend homedive-prod-backend homedive-prod-tileserver \
  --region us-east-1 \
  --query 'services[].{name:serviceName,running:runningCount,pending:pendingCount,desired:desiredCount}'
```

## Frontend Target Health

```sh
AWS_PROFILE=homedive aws elbv2 describe-target-health \
  --target-group-arn arn:aws:elasticloadbalancing:us-east-1:306570692823:targetgroup/homedive-prod-fe-tg/d3a6cb9060a0dfef \
  --region us-east-1
```
