# One-time bootstrap, run by hand with admin credentials:
#   terraform init && terraform apply
# Creates the remote-state bucket and the two roles GitHub Actions uses to
# run Terraform. State for THIS folder is local on purpose (chicken and egg);
# it only holds these few resources, so keep terraform.tfstate somewhere safe
# or re-import if you lose it.

terraform {
  required_version = ">= 1.11.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "pnr-tracker"
      ManagedBy = "terraform-bootstrap"
    }
  }
}

variable "region" {
  type    = string
  default = "ap-south-1"
}

# GitHub's numeric owner/repo IDs, same form as infra/github-actions-trust-policy.json.
variable "github_subject_prefix" {
  type    = string
  default = "repo:amit-machine@234037959/pnr-tracker-aws@1351294652"
}

# GitHub Actions environment whose required reviewers gate `terraform apply`.
variable "apply_environment" {
  type    = string
  default = "production"
}

data "aws_caller_identity" "current" {}

locals {
  account_id  = data.aws_caller_identity.current.account_id
  bucket_name = "pnr-tracker-tfstate-${local.account_id}"
}

# The GitHub OIDC provider already exists (created for the Lambda deploy role).
data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

# ---- State bucket ----------------------------------------------------------

resource "aws_s3_bucket" "state" {
  bucket = local.bucket_name

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "state_tls_only" {
  bucket = aws_s3_bucket.state.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.state.arn, "${aws_s3_bucket.state.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })

  depends_on = [aws_s3_bucket_public_access_block.state]
}

# ---- GitHub Actions roles --------------------------------------------------

locals {
  oidc_arn = data.aws_iam_openid_connect_provider.github.arn

  state_read = [{
    Effect   = "Allow"
    Action   = ["s3:ListBucket"]
    Resource = aws_s3_bucket.state.arn
    }, {
    Effect   = "Allow"
    Action   = ["s3:GetObject"]
    Resource = "${aws_s3_bucket.state.arn}/*"
  }]

  state_write = [{
    Effect   = "Allow"
    Action   = ["s3:ListBucket"]
    Resource = aws_s3_bucket.state.arn
    }, {
    # includes the .tflock object used for locking
    Effect   = "Allow"
    Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    Resource = "${aws_s3_bucket.state.arn}/*"
  }]
}

data "aws_iam_policy_document" "trust_plan" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [local.oidc_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["${var.github_subject_prefix}:pull_request", "${var.github_subject_prefix}:ref:refs/heads/main"]
    }
  }
}

data "aws_iam_policy_document" "trust_apply" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [local.oidc_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["${var.github_subject_prefix}:environment:${var.apply_environment}"]
    }
  }
}

# Plan: read-only everywhere. Plans run with -lock=false, so no state writes.
resource "aws_iam_role" "plan" {
  name               = "github-actions-pnr-terraform-plan"
  assume_role_policy = data.aws_iam_policy_document.trust_plan.json
}

resource "aws_iam_role_policy_attachment" "plan_readonly" {
  role       = aws_iam_role.plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

resource "aws_iam_role_policy" "plan_state" {
  name   = "state-read"
  role   = aws_iam_role.plan.id
  policy = jsonencode({ Version = "2012-10-17", Statement = local.state_read })
}

# Apply: only usable from the gated GitHub environment, scoped to this app's resources.
resource "aws_iam_role" "apply" {
  name               = "github-actions-pnr-terraform-apply"
  assume_role_policy = data.aws_iam_policy_document.trust_apply.json
}

resource "aws_iam_role_policy" "apply" {
  name = "manage-pnr-tracker"
  role = aws_iam_role.apply.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(local.state_write, [
      {
        Effect   = "Allow"
        Action   = "dynamodb:*"
        Resource = ["arn:aws:dynamodb:${var.region}:${local.account_id}:table/pnr-tracking", "arn:aws:dynamodb:${var.region}:${local.account_id}:table/pnr-tracking/*"]
      },
      {
        Effect   = "Allow"
        Action   = "lambda:*"
        Resource = "arn:aws:lambda:${var.region}:${local.account_id}:function:pnr-*"
      },
      {
        Effect   = "Allow"
        Action   = "apigateway:*"
        Resource = ["arn:aws:apigateway:${var.region}::/apis", "arn:aws:apigateway:${var.region}::/apis/*", "arn:aws:apigateway:${var.region}::/tags/*"]
      },
      {
        Effect   = "Allow"
        Action   = "scheduler:*"
        Resource = "arn:aws:scheduler:${var.region}:${local.account_id}:schedule/default/pnr-tracker-*"
      },
      {
        Effect   = "Allow"
        Action   = "logs:*"
        Resource = ["arn:aws:logs:${var.region}:${local.account_id}:log-group:/aws/lambda/pnr-*", "arn:aws:logs:${var.region}:${local.account_id}:log-group:/aws/lambda/pnr-*:*"]
      },
      {
        Effect   = "Allow"
        Action   = ["logs:DescribeLogGroups", "logs:ListTagsForResource", "logs:ListTagsLogGroup"]
        Resource = "*"
      },
      {
        # Roles Terraform creates for the Lambdas and the scheduler.
        Effect = "Allow"
        Action = [
          "iam:CreateRole", "iam:DeleteRole", "iam:GetRole", "iam:UpdateRole", "iam:UpdateAssumeRolePolicy",
          "iam:TagRole", "iam:UntagRole", "iam:ListRoleTags", "iam:PassRole",
          "iam:PutRolePolicy", "iam:GetRolePolicy", "iam:DeleteRolePolicy", "iam:ListRolePolicies",
          "iam:AttachRolePolicy", "iam:DetachRolePolicy", "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole",
        ]
        Resource = "arn:aws:iam::${local.account_id}:role/pnr-tracker-*"
      },
      {
        # Manage the secret's existence and settings, but NOT read or write its value.
        Effect = "Allow"
        Action = [
          "secretsmanager:CreateSecret", "secretsmanager:DeleteSecret", "secretsmanager:DescribeSecret",
          "secretsmanager:UpdateSecret", "secretsmanager:TagResource", "secretsmanager:UntagResource",
          "secretsmanager:GetResourcePolicy", "secretsmanager:PutResourcePolicy", "secretsmanager:DeleteResourcePolicy",
          "secretsmanager:RestoreSecret",
        ]
        Resource = "arn:aws:secretsmanager:${var.region}:${local.account_id}:secret:pnr-tracker/*"
      },
      {
        Effect   = "Allow"
        Action   = "sts:GetCallerIdentity"
        Resource = "*"
      },
    ])
  })
}

# Health check: metadata and logs only (no reading of DynamoDB items), usable from
# the manual "AWS health check" workflow on main. ViewOnlyAccess is a managed policy
# that AWS extends to new services, so resources added later are covered too.
data "aws_iam_policy_document" "trust_health" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [local.oidc_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["${var.github_subject_prefix}:ref:refs/heads/main"]
    }
  }
}

resource "aws_iam_role" "health" {
  name               = "github-actions-pnr-health-check"
  assume_role_policy = data.aws_iam_policy_document.trust_health.json
}

resource "aws_iam_role_policy_attachment" "health_viewonly" {
  role       = aws_iam_role.health.name
  policy_arn = "arn:aws:iam::aws:policy/job-function/ViewOnlyAccess"
}

resource "aws_iam_role_policy" "health_logs" {
  name = "read-logs-and-metrics"
  role = aws_iam_role.health.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "logs:Describe*", "logs:Get*", "logs:FilterLogEvents", "logs:StartQuery", "logs:StopQuery",
        "cloudwatch:Get*", "cloudwatch:List*", "cloudwatch:Describe*",
        "lambda:GetFunctionConfiguration", "scheduler:GetSchedule",
      ]
      Resource = "*"
      }, {
      # Metadata only (exists, has a value, last changed). Cannot read the value.
      Effect   = "Allow"
      Action   = ["secretsmanager:DescribeSecret"]
      Resource = "arn:aws:secretsmanager:${var.region}:${local.account_id}:secret:pnr-tracker/*"
    }]
  })
}

output "state_bucket" {
  value = aws_s3_bucket.state.bucket
}

output "plan_role_arn" {
  value = aws_iam_role.plan.arn
}

output "apply_role_arn" {
  value = aws_iam_role.apply.arn
}

output "health_role_arn" {
  value = aws_iam_role.health.arn
}
