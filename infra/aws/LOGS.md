# AWS Logs

Region: `us-east-1`

## Log Groups

- backend: `/aws/lambda/homedive-prod-backend`

## Tail Logs

```sh
AWS_PROFILE=homedive aws logs tail /aws/lambda/homedive-prod-backend \
  --region us-east-1 \
  --follow
```

## Inspect One Stream

List recent streams:

```sh
AWS_PROFILE=homedive aws logs describe-log-streams \
  --log-group-name /aws/lambda/homedive-prod-backend \
  --region us-east-1 \
  --order-by LastEventTime \
  --descending \
  --max-items 5
```

Read one stream:

```sh
AWS_PROFILE=homedive aws logs get-log-events \
  --log-group-name /aws/lambda/homedive-prod-backend \
  --log-stream-name <lambda-log-stream> \
  --region us-east-1 \
  --limit 100
```

## CloudFront Status

```sh
AWS_PROFILE=homedive aws cloudfront get-distribution \
  --id <cloudfront-distribution-id> \
  --region us-east-1 \
  --query 'Distribution.{domain:DomainName,status:Status,enabled:DistributionConfig.Enabled}'
```
