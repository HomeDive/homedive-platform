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

data "aws_secretsmanager_secret" "backend_origin_secret" {
  name = "/${var.project_name}/${var.environment}/backend/origin_secret"
}

data "aws_secretsmanager_secret_version" "backend_origin_secret" {
  secret_id = data.aws_secretsmanager_secret.backend_origin_secret.id
}

data "aws_secretsmanager_secret" "backend_otel_exporter_otlp_headers" {
  count = var.backend_otel_exporter_otlp_endpoint != "" ? 1 : 0
  name  = "/${var.project_name}/${var.environment}/backend/otel_exporter_otlp_headers"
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

data "aws_cloudfront_cache_policy" "caching_disabled" {
  name = "Managed-CachingDisabled"
}

data "aws_cloudfront_cache_policy" "caching_optimized" {
  name = "Managed-CachingOptimized"
}

data "aws_cloudfront_origin_request_policy" "all_viewer_except_host" {
  name = "Managed-AllViewerExceptHostHeader"
}

data "aws_acm_certificate" "frontend" {
  provider = aws.us_east_1
  domain   = local.frontend_domain_host
  statuses = ["ISSUED"]
}

locals {
  name_prefix                 = "${var.project_name}-${var.environment}"
  data_artifacts_bucket_name  = "homedive-data-artefacts"
  frontend_static_bucket_name = "${local.name_prefix}-frontend-static-${data.aws_caller_identity.current.account_id}"
  frontend_domain             = trimsuffix(var.frontend_domain, "/")
  frontend_domain_host        = replace(replace(local.frontend_domain, "https://", ""), "http://", "")
  frontend_aliases            = local.frontend_domain_host == "" ? [] : [local.frontend_domain_host, "www.${local.frontend_domain_host}"]
  backend_function_url_domain = trimsuffix(replace(aws_lambda_function_url.backend.function_url, "https://", ""), "/")
  frontend_public_url         = local.frontend_domain
  backend_secret_arns = concat(
    [
      data.aws_secretsmanager_secret.backend_gemini_api_key.arn,
      data.aws_secretsmanager_secret.backend_supabase_key.arn,
      data.aws_secretsmanager_secret.backend_stripe_secret_key.arn,
      data.aws_secretsmanager_secret.backend_stripe_webhook_secret.arn,
      data.aws_secretsmanager_secret.backend_origin_secret.arn,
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

resource "aws_s3_bucket" "frontend_static" {
  bucket        = local.frontend_static_bucket_name
  force_destroy = true
  tags          = local.common_tags
}

resource "aws_s3_bucket_public_access_block" "frontend_static" {
  bucket                  = aws_s3_bucket.frontend_static.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket" "data_artifacts" {
  bucket        = local.data_artifacts_bucket_name
  force_destroy = true
  tags          = local.common_tags
}

resource "aws_s3_bucket_public_access_block" "data_artifacts" {
  bucket                  = aws_s3_bucket.data_artifacts.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_ecr_repository" "backend" {
  name         = "${var.project_name}-backend"
  force_delete = true
  tags         = local.common_tags
}

resource "aws_ecr_lifecycle_policy" "backend" {
  repository = aws_ecr_repository.backend.name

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
      },
    ]
  })
}

resource "aws_cloudwatch_log_group" "backend" {
  name              = "/aws/lambda/${local.name_prefix}-backend"
  retention_in_days = 14
  tags              = local.common_tags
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
        ORIGIN_SECRET_SECRET_NAME         = data.aws_secretsmanager_secret.backend_origin_secret.name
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
  authorization_type = "NONE"

  cors {
    allow_credentials = true
    allow_headers     = ["*"]
    allow_methods     = ["*"]
    allow_origins     = [local.frontend_public_url]
    expose_headers = [
      "x-homedive-user-tier",
      "x-homedive-search-limit",
      "x-homedive-search-remaining",
      "x-homedive-login-required",
    ]
    max_age = 300
  }
}

resource "aws_lambda_permission" "backend_function_url" {
  statement_id           = "AllowPublicFunctionUrlInvoke"
  action                 = "lambda:InvokeFunctionUrl"
  function_name          = aws_lambda_function.backend.function_name
  principal              = "*"
  function_url_auth_type = "NONE"
}

resource "aws_lambda_permission" "backend_function_url_invoke" {
  statement_id  = "AllowPublicFunctionUrlInvokeFunction"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.backend.function_name
  principal     = "*"
}

resource "aws_cloudfront_origin_access_control" "frontend_static" {
  name                              = "${local.name_prefix}-frontend-static"
  description                       = "CloudFront access to HomeDive frontend static bucket"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_origin_access_control" "data_artifacts" {
  name                              = "${local.name_prefix}-data-artifacts"
  description                       = "CloudFront access to HomeDive data artefacts bucket"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_function" "viewer_request" {
  name    = "${local.name_prefix}-viewer-request"
  runtime = "cloudfront-js-2.0"
  publish = true
  code    = <<-EOT
function queryString(request) {
  var keys = Object.keys(request.querystring);
  if (keys.length === 0) {
    return '';
  }
  var parts = [];
  for (var i = 0; i < keys.length; i++) {
    var key = keys[i];
    var item = request.querystring[key];
    parts.push(key + '=' + item.value);
  }
  return '?' + parts.join('&');
}

function handler(event) {
  var request = event.request;
  var host = request.headers.host && request.headers.host.value;
  if (host && host.slice(0, 4) === 'www.') {
    return {
      statusCode: 301,
      statusDescription: 'Moved Permanently',
      headers: {
        location: { value: 'https://' + host.slice(4) + request.uri + queryString(request) }
      }
    };
  }

  if (request.uri.indexOf('/search/') === 0) {
    request.uri = '/search/index.html';
    return request;
  }

  if (request.uri === '/') {
    request.uri = '/index.html';
    return request;
  }

  if (request.uri.slice(-1) === '/') {
    request.uri = request.uri + 'index.html';
    return request;
  }

  if (request.uri.indexOf('.') === -1) {
    request.uri = request.uri + '/index.html';
  }

  return request;
}
EOT
}

resource "aws_cloudfront_function" "www_redirect" {
  name    = "${local.name_prefix}-www-redirect"
  runtime = "cloudfront-js-2.0"
  publish = true
  code    = <<-EOT
function queryString(request) {
  var keys = Object.keys(request.querystring);
  if (keys.length === 0) {
    return '';
  }
  var parts = [];
  for (var i = 0; i < keys.length; i++) {
    var key = keys[i];
    var item = request.querystring[key];
    parts.push(key + '=' + item.value);
  }
  return '?' + parts.join('&');
}

function handler(event) {
  var request = event.request;
  var host = request.headers.host && request.headers.host.value;
  if (host && host.slice(0, 4) === 'www.') {
    return {
      statusCode: 301,
      statusDescription: 'Moved Permanently',
      headers: {
        location: { value: 'https://' + host.slice(4) + request.uri + queryString(request) }
      }
    };
  }
  return request;
}
EOT
}

resource "aws_cloudfront_distribution" "frontend" {
  enabled             = true
  is_ipv6_enabled     = true
  comment             = "${local.name_prefix} static frontend"
  aliases             = local.frontend_aliases
  default_root_object = "index.html"
  price_class         = "PriceClass_100"

  origin {
    origin_id                = "frontend-static"
    domain_name              = aws_s3_bucket.frontend_static.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.frontend_static.id
  }

  origin {
    origin_id                = "data-artifacts"
    domain_name              = aws_s3_bucket.data_artifacts.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.data_artifacts.id
  }

  origin {
    origin_id   = "backend-lambda"
    domain_name = local.backend_function_url_domain

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "https-only"
      origin_ssl_protocols   = ["TLSv1.2"]
    }

    custom_header {
      name  = "x-homedive-origin-secret"
      value = data.aws_secretsmanager_secret_version.backend_origin_secret.secret_string
    }
  }

  default_cache_behavior {
    target_origin_id       = "frontend-static"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD", "OPTIONS"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true
    cache_policy_id        = data.aws_cloudfront_cache_policy.caching_optimized.id

    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.viewer_request.arn
    }
  }

  ordered_cache_behavior {
    path_pattern             = "/api/*"
    target_origin_id         = "backend-lambda"
    viewer_protocol_policy   = "redirect-to-https"
    allowed_methods          = ["DELETE", "GET", "HEAD", "OPTIONS", "PATCH", "POST", "PUT"]
    cached_methods           = ["GET", "HEAD"]
    cache_policy_id          = data.aws_cloudfront_cache_policy.caching_disabled.id
    origin_request_policy_id = data.aws_cloudfront_origin_request_policy.all_viewer_except_host.id
    compress                 = true

    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.www_redirect.arn
    }
  }

  ordered_cache_behavior {
    path_pattern           = "/tiles/*"
    target_origin_id       = "data-artifacts"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD", "OPTIONS"]
    cached_methods         = ["GET", "HEAD"]
    cache_policy_id        = data.aws_cloudfront_cache_policy.caching_optimized.id
    compress               = true

    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.www_redirect.arn
    }
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = data.aws_acm_certificate.frontend.arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  tags = local.common_tags
}

data "aws_iam_policy_document" "frontend_static_bucket" {
  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.frontend_static.arn}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.frontend.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "frontend_static" {
  bucket = aws_s3_bucket.frontend_static.id
  policy = data.aws_iam_policy_document.frontend_static_bucket.json
}

data "aws_iam_policy_document" "data_artifacts_bucket" {
  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.data_artifacts.arn}/tiles/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.frontend.arn]
    }
  }

  # The tile pyramid is sparse: tiles outside the UK are never written. Without
  # s3:ListBucket, S3 answers those with 403, which mapbox-gl raises as a load
  # error; with it, S3 returns 404 and mapbox-gl treats the tile as empty.
  statement {
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.data_artifacts.arn]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.frontend.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "data_artifacts" {
  bucket = aws_s3_bucket.data_artifacts.id
  policy = data.aws_iam_policy_document.data_artifacts_bucket.json
}
