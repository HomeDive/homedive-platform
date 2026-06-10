data "aws_vpc" "default" {
  default = true
}

data "aws_caller_identity" "current" {}

data "aws_secretsmanager_secret" "backend_gemini_api_key" {
  name = "/${var.project_name}/${var.environment}/backend/gemini_api_key"
}

data "aws_secretsmanager_secret" "backend_supabase_key" {
  name = "/${var.project_name}/${var.environment}/backend/supabase_key"
}

data "aws_secretsmanager_secret" "backend_stripe_secret_key" {
  name = "/${var.project_name}/${var.environment}/backend/stripe_secret_key"
}

data "aws_secretsmanager_secret" "backend_stripe_webhook_secret" {
  name = "/${var.project_name}/${var.environment}/backend/stripe_webhook_secret"
}

data "aws_secretsmanager_secret" "backend_otel_exporter_otlp_headers" {
  count = var.backend_otel_exporter_otlp_endpoint != "" ? 1 : 0
  name  = "/${var.project_name}/${var.environment}/backend/otel_exporter_otlp_headers"
}

data "aws_iam_policy_document" "ecs_task_assume_role" {
  statement {
    effect = "Allow"

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }

    actions = ["sts:AssumeRole"]
  }
}

data "aws_iam_policy_document" "lambda_assume_role" {
  statement {
    effect = "Allow"

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }

    actions = ["sts:AssumeRole"]
  }
}

locals {
  name_prefix                = "${var.project_name}-${var.environment}"
  data_artifacts_bucket_name = "homedive-data-artefacts"
  data_artifacts_bucket_arn  = "arn:aws:s3:::${local.data_artifacts_bucket_name}"
  pmtiles_s3_key             = "tiles/constituencies.pmtiles"
  pmtiles_s3_object_arn      = "${local.data_artifacts_bucket_arn}/${local.pmtiles_s3_key}"
  frontend_public_url        = var.frontend_domain != "" ? trimsuffix(var.frontend_domain, "/") : "http://${aws_lb.this.dns_name}"
  frontend_api_base_url      = var.frontend_api_base_url != "" ? var.frontend_api_base_url : aws_lambda_function_url.backend.function_url
  frontend_tiles_proxy_url   = "${local.frontend_public_url}/api/tiles"
  frontend_ecr_repo_url      = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.aws_region}.amazonaws.com/${var.project_name}-frontend"
  backend_ecr_repo_url       = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.aws_region}.amazonaws.com/${var.project_name}-backend"
  backend_secret_arns = concat(
    [
      data.aws_secretsmanager_secret.backend_gemini_api_key.arn,
      data.aws_secretsmanager_secret.backend_supabase_key.arn,
      data.aws_secretsmanager_secret.backend_stripe_secret_key.arn,
      data.aws_secretsmanager_secret.backend_stripe_webhook_secret.arn,
    ],
    var.backend_otel_exporter_otlp_endpoint != "" ? [
      data.aws_secretsmanager_secret.backend_otel_exporter_otlp_headers[0].arn,
    ] : [],
  )

  common_tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

resource "aws_ecs_cluster" "this" {
  name = "${local.name_prefix}-cluster"
  tags = local.common_tags
}

resource "aws_ecr_lifecycle_policy" "frontend" {
  repository = "${var.project_name}-frontend"

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Expire untagged images older than 7 days"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 7
        }
        action = {
          type = "expire"
        }
      },
      {
        rulePriority = 2
        description  = "Keep the last 10 tagged images"
        selection = {
          tagStatus   = "any"
          countType   = "imageCountMoreThan"
          countNumber = 10
        }
        action = {
          type = "expire"
        }
      }
    ]
  })
}

resource "aws_ecr_lifecycle_policy" "backend" {
  repository = "${var.project_name}-backend"

  policy = aws_ecr_lifecycle_policy.frontend.policy
}

resource "aws_cloudwatch_log_group" "frontend" {
  name              = "/ecs/${local.name_prefix}/frontend"
  retention_in_days = 14
  tags              = local.common_tags
}

resource "aws_cloudwatch_log_group" "backend" {
  name              = "/aws/lambda/${local.name_prefix}-backend"
  retention_in_days = 14
  tags              = local.common_tags
}

resource "aws_iam_role" "execution" {
  name               = "${local.name_prefix}-ecs-execution-role"
  assume_role_policy = data.aws_iam_policy_document.ecs_task_assume_role.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy_attachment" "execution" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role" "frontend_task" {
  name               = "${local.name_prefix}-frontend-task-role"
  assume_role_policy = data.aws_iam_policy_document.ecs_task_assume_role.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy" "frontend_pmtiles_s3_read" {
  name = "${local.name_prefix}-frontend-pmtiles-s3-read"
  role = aws_iam_role.frontend_task.id

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = [
          "s3:GetObject"
        ],
        Resource = local.pmtiles_s3_object_arn
      }
    ]
  })
}

resource "aws_security_group" "alb" {
  name        = "${local.name_prefix}-alb-sg"
  description = "ALB security group"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = local.common_tags
}

resource "aws_security_group" "ecs" {
  name        = "${local.name_prefix}-ecs-sg"
  description = "ECS task security group"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    from_port       = 3000
    to_port         = 3000
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = local.common_tags
}

resource "aws_lb" "this" {
  name               = "${local.name_prefix}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = var.public_subnet_ids
  tags               = local.common_tags
}

resource "aws_lb_target_group" "frontend" {
  name        = "${substr(local.name_prefix, 0, 18)}-fe-tg"
  port        = 3000
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = data.aws_vpc.default.id

  health_check {
    path                = "/"
    protocol            = "HTTP"
    matcher             = "200-399"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

resource "aws_lb_listener" "frontend_http_forward" {
  count             = var.frontend_acm_certificate_arn == "" ? 1 : 0
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.frontend.arn
  }
}

resource "aws_lb_listener" "frontend_http_redirect" {
  count             = var.frontend_acm_certificate_arn != "" ? 1 : 0
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"

    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

resource "aws_lb_listener" "frontend_https" {
  count             = var.frontend_acm_certificate_arn != "" ? 1 : 0
  load_balancer_arn = aws_lb.this.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.frontend_acm_certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.frontend.arn
  }
}

resource "aws_ecs_task_definition" "frontend" {
  family                   = "${local.name_prefix}-frontend"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = tostring(var.frontend_cpu)
  memory                   = tostring(var.frontend_memory)
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.frontend_task.arn

  container_definitions = jsonencode([
    {
      name      = "frontend"
      image     = var.frontend_image
      essential = true
      portMappings = [
        {
          containerPort = 3000
          protocol      = "tcp"
        }
      ]
      # NEXT_PUBLIC_* and MAX_SEARCH_LENGTH_CHARS are baked into the JS bundle
      # at build time via .env.production. Only server-side vars are set here.
      environment = [
        { name = "API_BASE_URL", value = local.frontend_api_base_url },
        { name = "ENABLE_MOCK_SEARCH", value = tostring(var.frontend_enable_mock_search) },
        { name = "PMTILES_S3_BUCKET", value = local.data_artifacts_bucket_name },
        { name = "PMTILES_S3_KEY", value = local.pmtiles_s3_key }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.frontend.name
          awslogs-region        = var.aws_region
          awslogs-stream-prefix = "ecs"
        }
      }
    }
  ])

  tags = local.common_tags
}

resource "aws_iam_role" "backend_lambda" {
  name               = "${local.name_prefix}-backend-lambda-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy_attachment" "backend_lambda_logs" {
  role       = aws_iam_role.backend_lambda.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "backend_lambda_secrets_read" {
  name = "${local.name_prefix}-backend-lambda-secrets-read"
  role = aws_iam_role.backend_lambda.id

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = [
          "secretsmanager:GetSecretValue",
        ],
        Resource = local.backend_secret_arns
      },
      {
        Effect = "Allow",
        Action = [
          "kms:Decrypt",
        ],
        Resource = "*"
      }
    ]
  })
}

resource "aws_lambda_function" "backend" {
  function_name = "${local.name_prefix}-backend"
  package_type  = "Image"
  image_uri     = var.backend_image
  role          = aws_iam_role.backend_lambda.arn
  memory_size   = var.backend_lambda_memory_size
  timeout       = var.backend_lambda_timeout_seconds

  environment {
    variables = merge(
      {
        GEMINI_MODEL                      = var.backend_gemini_model
        DATA_DIRECTORY                    = var.data_directory
        FRONTEND_DOMAIN                   = local.frontend_public_url
        SUPABASE_URL                      = var.supabase_url
        DATABASE_DEV_OR_PROD              = var.backend_database_dev_or_prod
        LOG_LEVEL                         = var.backend_log_level
        AWS_LWA_ASYNC_INIT                = "true"
        AWS_LWA_PORT                      = "8000"
        AWS_LWA_READINESS_CHECK_PATH      = "/healthz"
        ENABLE_TELEMETRY                  = tostring(var.backend_enable_telemetry)
        OTEL_SERVICE_NAME                 = var.backend_otel_service_name
        OTEL_EXPORTER_OTLP_ENDPOINT       = var.backend_otel_exporter_otlp_endpoint
        OTEL_RESOURCE_ATTRIBUTES          = "deployment.environment=${var.environment},service.namespace=${var.project_name}"
        SEARCH_CACHE_TTL_SECONDS          = tostring(var.backend_search_cache_ttl_seconds)
        SEARCH_CACHE_MAX_ENTRIES          = tostring(var.backend_search_cache_max_entries)
        MAX_SEARCH_LENGTH_CHARS           = tostring(var.max_search_length_chars)
        TIER_A_SEARCH_LIMIT               = tostring(var.backend_tier_a_search_limit)
        TIER_B_SEARCH_LIMIT               = tostring(var.backend_tier_b_search_limit)
        TIER_C_SEARCH_LIMIT               = tostring(var.backend_tier_c_search_limit)
        STRIPE_PRICE_ID                   = var.backend_stripe_price_id
        GEMINI_API_KEY_SECRET_NAME        = data.aws_secretsmanager_secret.backend_gemini_api_key.name
        SUPABASE_KEY_SECRET_NAME          = data.aws_secretsmanager_secret.backend_supabase_key.name
        STRIPE_SECRET_KEY_SECRET_NAME     = data.aws_secretsmanager_secret.backend_stripe_secret_key.name
        STRIPE_WEBHOOK_SECRET_SECRET_NAME = data.aws_secretsmanager_secret.backend_stripe_webhook_secret.name
      },
      var.backend_otel_exporter_otlp_endpoint != "" ? {
        OTEL_EXPORTER_OTLP_HEADERS_SECRET_NAME = data.aws_secretsmanager_secret.backend_otel_exporter_otlp_headers[0].name
      } : {},
    )
  }

  depends_on = [
    aws_cloudwatch_log_group.backend,
    aws_iam_role_policy_attachment.backend_lambda_logs,
    aws_iam_role_policy.backend_lambda_secrets_read,
  ]

  tags = local.common_tags
}

resource "aws_lambda_function_url" "backend" {
  function_name      = aws_lambda_function.backend.function_name
  authorization_type = "AWS_IAM"

  cors {
    allow_credentials = true
    allow_headers     = ["*"]
    allow_methods     = ["*"]
    allow_origins     = [local.frontend_public_url]
    max_age           = 300
  }
}

resource "aws_lambda_permission" "frontend_backend_function_url" {
  statement_id           = "AllowFrontendFunctionUrlInvoke"
  action                 = "lambda:InvokeFunctionUrl"
  function_name          = aws_lambda_function.backend.function_name
  principal              = aws_iam_role.frontend_task.arn
  function_url_auth_type = "AWS_IAM"
}

resource "aws_lambda_permission" "frontend_backend_function" {
  statement_id  = "AllowFrontendFunctionInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.backend.function_name
  principal     = aws_iam_role.frontend_task.arn
}

resource "aws_iam_role_policy" "frontend_backend_lambda_invoke" {
  name = "${local.name_prefix}-frontend-backend-lambda-invoke"
  role = aws_iam_role.frontend_task.id

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = [
          "lambda:InvokeFunctionUrl",
        ],
        Resource = aws_lambda_function.backend.arn,
        Condition = {
          StringEquals = {
            "lambda:FunctionUrlAuthType" = "AWS_IAM"
          }
        }
      },
      {
        Effect = "Allow",
        Action = [
          "lambda:InvokeFunction",
        ],
        Resource = aws_lambda_function.backend.arn
      }
    ]
  })
}

resource "aws_ecs_service" "frontend" {
  name            = "${local.name_prefix}-frontend"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.frontend.arn
  desired_count   = var.frontend_desired_count
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = var.public_subnet_ids
    security_groups  = [aws_security_group.ecs.id]
    assign_public_ip = true
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.frontend.arn
    container_name   = "frontend"
    container_port   = 3000
  }

  depends_on = [
    aws_lb_listener.frontend_http_forward,
    aws_lb_listener.frontend_http_redirect,
    aws_lb_listener.frontend_https
  ]
  tags = local.common_tags
}
