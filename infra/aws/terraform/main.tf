data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

data "aws_caller_identity" "current" {}

data "aws_secretsmanager_secret" "frontend_supabase_publishable_key" {
  name = "/${var.project_name}/${var.environment}/frontend/next_public_supabase_publishable_key"
}

data "aws_secretsmanager_secret" "frontend_mapbox_token" {
  name = "/${var.project_name}/${var.environment}/frontend/next_public_mapbox_token"
}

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

locals {
  name_prefix                           = "${var.project_name}-${var.environment}"
  internal_dns_namespace_name           = "${local.name_prefix}.internal"
  data_artifacts_bucket_name            = "homedive-data-artefacts"
  data_artifacts_bucket_arn             = "arn:aws:s3:::${local.data_artifacts_bucket_name}"
  data_release_prefix                   = "releases/${var.data_version}"
  frontend_public_url                   = var.frontend_domain != "" ? trimsuffix(var.frontend_domain, "/") : "http://${aws_lb.this.dns_name}"
  frontend_api_base_url                 = var.frontend_api_base_url != "" ? var.frontend_api_base_url : "http://${aws_service_discovery_service.backend.name}.${aws_service_discovery_private_dns_namespace.internal.name}:8000"
  frontend_tileserver_internal_base_url = var.frontend_tileserver_internal_base_url != "" ? var.frontend_tileserver_internal_base_url : "http://${aws_service_discovery_service.tileserver.name}.${aws_service_discovery_private_dns_namespace.internal.name}:8080"
  frontend_tiles_proxy_url              = "${local.frontend_public_url}/api/tiles"
  backend_search_cache_url              = var.backend_search_cache_url != "" ? var.backend_search_cache_url : "redis://${aws_service_discovery_service.redis.name}.${aws_service_discovery_private_dns_namespace.internal.name}:6379/0"
  frontend_ecr_repo_url                 = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.aws_region}.amazonaws.com/${var.project_name}-frontend"
  backend_ecr_repo_url                  = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.aws_region}.amazonaws.com/${var.project_name}-backend"
  execution_secret_arns = concat(
    [
      data.aws_secretsmanager_secret.frontend_supabase_publishable_key.arn,
      data.aws_secretsmanager_secret.frontend_mapbox_token.arn,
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

resource "aws_cloudwatch_log_group" "frontend" {
  name              = "/ecs/${local.name_prefix}/frontend"
  retention_in_days = 14
  tags              = local.common_tags
}

resource "aws_cloudwatch_log_group" "backend" {
  name              = "/ecs/${local.name_prefix}/backend"
  retention_in_days = 14
  tags              = local.common_tags
}

resource "aws_cloudwatch_log_group" "tileserver" {
  name              = "/ecs/${local.name_prefix}/tileserver"
  retention_in_days = 14
  tags              = local.common_tags
}

resource "aws_cloudwatch_log_group" "redis" {
  name              = "/ecs/${local.name_prefix}/redis"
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

resource "aws_iam_role_policy" "execution_secrets_read" {
  name = "${local.name_prefix}-execution-secrets-read"
  role = aws_iam_role.execution.id

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = [
          "secretsmanager:GetSecretValue",
        ],
        Resource = local.execution_secret_arns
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

resource "aws_iam_role" "task" {
  name               = "${local.name_prefix}-ecs-task-role"
  assume_role_policy = data.aws_iam_policy_document.ecs_task_assume_role.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy" "task_s3_read" {
  name = "${local.name_prefix}-task-s3-read"
  role = aws_iam_role.task.id

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = [
          "s3:GetBucketLocation",
          "s3:ListBucket"
        ],
        Resource = local.data_artifacts_bucket_arn
      },
      {
        Effect = "Allow",
        Action = [
          "s3:GetObject"
        ],
        Resource = "${local.data_artifacts_bucket_arn}/*"
      }
    ]
  })
}

resource "aws_service_discovery_private_dns_namespace" "internal" {
  name = local.internal_dns_namespace_name
  vpc  = data.aws_vpc.default.id
  tags = local.common_tags
}

resource "aws_service_discovery_service" "backend" {
  name = "backend"

  dns_config {
    namespace_id = aws_service_discovery_private_dns_namespace.internal.id

    dns_records {
      ttl  = 10
      type = "A"
    }

    routing_policy = "MULTIVALUE"
  }

  health_check_custom_config {
    failure_threshold = 1
  }

  tags = local.common_tags
}

resource "aws_service_discovery_service" "tileserver" {
  name = "tileserver"

  dns_config {
    namespace_id = aws_service_discovery_private_dns_namespace.internal.id

    dns_records {
      ttl  = 10
      type = "A"
    }

    routing_policy = "MULTIVALUE"
  }

  health_check_custom_config {
    failure_threshold = 1
  }

  tags = local.common_tags
}

resource "aws_service_discovery_service" "redis" {
  name = "redis"

  dns_config {
    namespace_id = aws_service_discovery_private_dns_namespace.internal.id

    dns_records {
      ttl  = 10
      type = "A"
    }

    routing_policy = "MULTIVALUE"
  }

  health_check_custom_config {
    failure_threshold = 1
  }

  tags = local.common_tags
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

  ingress {
    from_port = 8000
    to_port   = 8000
    protocol  = "tcp"
    self      = true
  }

  ingress {
    from_port = 8080
    to_port   = 8080
    protocol  = "tcp"
    self      = true
  }

  ingress {
    from_port = 6379
    to_port   = 6379
    protocol  = "tcp"
    self      = true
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
  subnets            = data.aws_subnets.default.ids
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
  task_role_arn            = aws_iam_role.task.arn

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
      environment = [
        { name = "NEXT_PUBLIC_SUPABASE_URL", value = var.supabase_url },
        { name = "API_BASE_URL", value = local.frontend_api_base_url },
        { name = "TILESERVER_INTERNAL_BASE_URL", value = local.frontend_tileserver_internal_base_url },
        { name = "ENABLE_MOCK_SEARCH", value = tostring(var.frontend_enable_mock_search) },
        { name = "NEXT_PUBLIC_ENABLE_TELEMETRY", value = tostring(var.frontend_enable_telemetry) },
        { name = "MAX_SEARCH_LENGTH_CHARS", value = tostring(var.max_search_length_chars) },
        { name = "NEXT_PUBLIC_POSTHOG_TOKEN", value = var.frontend_posthog_token },
        { name = "NEXT_PUBLIC_POSTHOG_HOST", value = var.frontend_posthog_host },
        { name = "NEXT_PUBLIC_GRAFANA_FARO_URL", value = var.frontend_grafana_faro_url },
        { name = "NEXT_PUBLIC_GRAFANA_FARO_APP_NAME", value = var.frontend_grafana_faro_app_name },
        { name = "NEXT_PUBLIC_SITE_URL", value = local.frontend_public_url }
      ]
      secrets = [
        { name = "NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY", valueFrom = data.aws_secretsmanager_secret.frontend_supabase_publishable_key.arn },
        { name = "NEXT_PUBLIC_MAPBOX_TOKEN", valueFrom = data.aws_secretsmanager_secret.frontend_mapbox_token.arn }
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

resource "aws_ecs_task_definition" "backend" {
  family                   = "${local.name_prefix}-backend"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = tostring(var.backend_cpu)
  memory                   = tostring(var.backend_memory)
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn

  volume {
    name = "backend-data"
  }

  container_definitions = jsonencode([
    {
      name      = "data-sync"
      image     = "public.ecr.aws/aws-cli/aws-cli:2.27.41"
      essential = false
      command = [
        "s3",
        "sync",
        "s3://${local.data_artifacts_bucket_name}/${local.data_release_prefix}/",
        var.data_directory
      ]
      mountPoints = [
        {
          sourceVolume  = "backend-data"
          containerPath = var.data_directory
          readOnly      = false
        }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.backend.name
          awslogs-region        = var.aws_region
          awslogs-stream-prefix = "data-sync"
        }
      }
    },
    {
      name      = "backend"
      image     = var.backend_image
      essential = true
      portMappings = [
        {
          containerPort = 8000
          protocol      = "tcp"
        }
      ]
      environment = [
        { name = "GEMINI_MODEL", value = var.backend_gemini_model },
        { name = "DATA_DIRECTORY", value = var.data_directory },
        { name = "DATA_VERSION", value = var.data_version },
        { name = "FRONTEND_DOMAIN", value = local.frontend_public_url },
        { name = "SUPABASE_URL", value = var.supabase_url },
        { name = "DATABASE_DEV_OR_PROD", value = var.backend_database_dev_or_prod },
        { name = "LOG_LEVEL", value = var.backend_log_level },
        { name = "ENABLE_TELEMETRY", value = tostring(var.backend_enable_telemetry) },
        { name = "OTEL_SERVICE_NAME", value = var.backend_otel_service_name },
        { name = "OTEL_EXPORTER_OTLP_ENDPOINT", value = var.backend_otel_exporter_otlp_endpoint },
        { name = "OTEL_RESOURCE_ATTRIBUTES", value = "deployment.environment=${var.environment},service.namespace=${var.project_name}" },
        { name = "SEARCH_CACHE_URL", value = local.backend_search_cache_url },
        { name = "SEARCH_CACHE_NAMESPACE", value = var.backend_search_cache_namespace },
        { name = "MAX_SEARCH_LENGTH_CHARS", value = tostring(var.max_search_length_chars) },
        { name = "TIER_A_SEARCH_LIMIT", value = tostring(var.backend_tier_a_search_limit) },
        { name = "TIER_B_SEARCH_LIMIT", value = tostring(var.backend_tier_b_search_limit) },
        { name = "TIER_C_SEARCH_LIMIT", value = tostring(var.backend_tier_c_search_limit) },
        { name = "STRIPE_PRICE_ID", value = var.backend_stripe_price_id }
      ]
      secrets = concat(
        [
          { name = "GEMINI_API_KEY", valueFrom = data.aws_secretsmanager_secret.backend_gemini_api_key.arn },
          { name = "SUPABASE_KEY", valueFrom = data.aws_secretsmanager_secret.backend_supabase_key.arn },
          { name = "STRIPE_SECRET_KEY", valueFrom = data.aws_secretsmanager_secret.backend_stripe_secret_key.arn },
          { name = "STRIPE_WEBHOOK_SECRET", valueFrom = data.aws_secretsmanager_secret.backend_stripe_webhook_secret.arn }
        ],
        var.backend_otel_exporter_otlp_endpoint != "" ? [
          { name = "OTEL_EXPORTER_OTLP_HEADERS", valueFrom = data.aws_secretsmanager_secret.backend_otel_exporter_otlp_headers[0].arn }
        ] : []
      )
      dependsOn = [
        {
          containerName = "data-sync"
          condition     = "SUCCESS"
        }
      ]
      mountPoints = [
        {
          sourceVolume  = "backend-data"
          containerPath = var.data_directory
          readOnly      = true
        }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.backend.name
          awslogs-region        = var.aws_region
          awslogs-stream-prefix = "ecs"
        }
      }
    }
  ])

  tags = local.common_tags
}

resource "aws_ecs_task_definition" "tileserver" {
  family                   = "${local.name_prefix}-tileserver"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = tostring(var.tileserver_cpu)
  memory                   = tostring(var.tileserver_memory)
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn

  volume {
    name = "tiles-data"
  }

  container_definitions = jsonencode([
    {
      name      = "tiles-data-sync"
      image     = "public.ecr.aws/aws-cli/aws-cli:2.27.41"
      essential = false
      command = [
        "s3",
        "sync",
        "s3://${local.data_artifacts_bucket_name}/${local.data_release_prefix}/",
        "/data"
      ]
      mountPoints = [
        {
          sourceVolume  = "tiles-data"
          containerPath = "/data"
          readOnly      = false
        }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.tileserver.name
          awslogs-region        = var.aws_region
          awslogs-stream-prefix = "data-sync"
        }
      }
    },
    {
      name      = "tileserver"
      image     = var.tileserver_image
      essential = true
      command   = ["--file", "/data/constituencies.mbtiles"]
      portMappings = [
        {
          containerPort = 8080
          protocol      = "tcp"
        }
      ]
      environment = [
        { name = "DATA_VERSION", value = var.data_version }
      ]
      dependsOn = [
        {
          containerName = "tiles-data-sync"
          condition     = "SUCCESS"
        }
      ]
      mountPoints = [
        {
          sourceVolume  = "tiles-data"
          containerPath = "/data"
          readOnly      = true
        }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.tileserver.name
          awslogs-region        = var.aws_region
          awslogs-stream-prefix = "ecs"
        }
      }
    }
  ])

  tags = local.common_tags
}

resource "aws_ecs_task_definition" "redis" {
  family                   = "${local.name_prefix}-redis"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = tostring(var.redis_cpu)
  memory                   = tostring(var.redis_memory)
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn

  container_definitions = jsonencode([
    {
      name      = "redis"
      image     = var.redis_image
      essential = true
      portMappings = [
        {
          containerPort = 6379
          protocol      = "tcp"
        }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.redis.name
          awslogs-region        = var.aws_region
          awslogs-stream-prefix = "ecs"
        }
      }
    }
  ])

  tags = local.common_tags
}

resource "aws_ecs_service" "frontend" {
  name            = "${local.name_prefix}-frontend"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.frontend.arn
  desired_count   = var.frontend_desired_count
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = data.aws_subnets.default.ids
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

resource "aws_ecs_service" "backend" {
  name            = "${local.name_prefix}-backend"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.backend.arn
  desired_count   = var.backend_desired_count
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = data.aws_subnets.default.ids
    security_groups  = [aws_security_group.ecs.id]
    assign_public_ip = true
  }

  service_registries {
    registry_arn = aws_service_discovery_service.backend.arn
  }

  tags = local.common_tags
}

resource "aws_ecs_service" "tileserver" {
  name            = "${local.name_prefix}-tileserver"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.tileserver.arn
  desired_count   = var.tileserver_desired_count
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = data.aws_subnets.default.ids
    security_groups  = [aws_security_group.ecs.id]
    assign_public_ip = true
  }

  service_registries {
    registry_arn = aws_service_discovery_service.tileserver.arn
  }

  tags = local.common_tags
}

resource "aws_ecs_service" "redis" {
  name            = "${local.name_prefix}-redis"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.redis.arn
  desired_count   = var.redis_desired_count
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = data.aws_subnets.default.ids
    security_groups  = [aws_security_group.ecs.id]
    assign_public_ip = true
  }

  service_registries {
    registry_arn = aws_service_discovery_service.redis.arn
  }

  tags = local.common_tags
}
