# Supabase keep-alive: a scheduled Lambda that issues a real PostgREST read so
# the free-tier project is not paused for inactivity. See infra/aws/README.md.

locals {
  supabase_table          = var.backend_database_dev_or_prod == "DEV" ? "UsersDev" : "UsersProd"
  supabase_keepalive_name = "${local.name_prefix}-supabase-keepalive"
}

data "archive_file" "supabase_keepalive" {
  type        = "zip"
  source_file = "${path.module}/keepalive/index.py"
  output_path = "${path.module}/keepalive/keepalive.zip"
}

resource "aws_cloudwatch_log_group" "supabase_keepalive" {
  name              = "/aws/lambda/${local.supabase_keepalive_name}"
  retention_in_days = 14
  tags              = local.common_tags
}

resource "aws_iam_role" "supabase_keepalive" {
  name               = "${local.supabase_keepalive_name}-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy_attachment" "supabase_keepalive_logs" {
  role       = aws_iam_role.supabase_keepalive.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "supabase_keepalive_secrets_read" {
  name = "${local.supabase_keepalive_name}-secrets-read"
  role = aws_iam_role.supabase_keepalive.id

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect   = "Allow",
        Action   = ["secretsmanager:GetSecretValue"],
        Resource = [data.aws_secretsmanager_secret.backend_supabase_key.arn]
      },
      {
        Effect   = "Allow",
        Action   = ["kms:Decrypt"],
        Resource = "*"
      }
    ]
  })
}

resource "aws_lambda_function" "supabase_keepalive" {
  function_name    = local.supabase_keepalive_name
  role             = aws_iam_role.supabase_keepalive.arn
  runtime          = "python3.12"
  handler          = "index.handler"
  filename         = data.archive_file.supabase_keepalive.output_path
  source_code_hash = data.archive_file.supabase_keepalive.output_base64sha256
  memory_size      = 128
  timeout          = 30

  environment {
    variables = {
      SUPABASE_URL             = var.supabase_url
      SUPABASE_TABLE           = local.supabase_table
      SUPABASE_KEY_SECRET_NAME = data.aws_secretsmanager_secret.backend_supabase_key.name
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.supabase_keepalive,
    aws_iam_role_policy_attachment.supabase_keepalive_logs,
    aws_iam_role_policy.supabase_keepalive_secrets_read,
  ]

  tags = local.common_tags
}

resource "aws_cloudwatch_event_rule" "supabase_keepalive" {
  name                = local.supabase_keepalive_name
  description         = "Trigger the Supabase keep-alive read"
  schedule_expression = var.supabase_keepalive_schedule_expression
  tags                = local.common_tags
}

resource "aws_cloudwatch_event_target" "supabase_keepalive" {
  rule = aws_cloudwatch_event_rule.supabase_keepalive.name
  arn  = aws_lambda_function.supabase_keepalive.arn
}

resource "aws_lambda_permission" "supabase_keepalive_events" {
  statement_id  = "AllowExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.supabase_keepalive.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.supabase_keepalive.arn
}

# Failure path: the keep-alive's own silent failure is the risk (it stops
# working and nobody notices until search dies again), so alarm on its errors.
resource "aws_sns_topic" "supabase_keepalive_alerts" {
  name = "${local.supabase_keepalive_name}-alerts"
  tags = local.common_tags
}

resource "aws_sns_topic_subscription" "supabase_keepalive_alerts_email" {
  count     = var.supabase_keepalive_alert_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.supabase_keepalive_alerts.arn
  protocol  = "email"
  endpoint  = var.supabase_keepalive_alert_email
}

resource "aws_cloudwatch_metric_alarm" "supabase_keepalive_errors" {
  alarm_name          = "${local.supabase_keepalive_name}-errors"
  alarm_description   = "Supabase keep-alive Lambda failed; the project may pause if this is not fixed."
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  statistic           = "Sum"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  period              = 86400
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"

  dimensions = {
    FunctionName = aws_lambda_function.supabase_keepalive.function_name
  }

  alarm_actions = [aws_sns_topic.supabase_keepalive_alerts.arn]
  ok_actions    = [aws_sns_topic.supabase_keepalive_alerts.arn]
  tags          = local.common_tags
}
