variable "enable_github_actions" {
  description = "Prepara il trust OIDC e il ruolo GitHub Actions per il lab."
  type        = bool
  default     = false
}

variable "github_oidc_provider_exists" {
  description = "Riusa il provider OIDC GitHub già presente nell'account."
  type        = bool
  default     = false
}

variable "github_deploy_policy_arns" {
  description = "ARN delle policy di deploy del lab, dopo la revisione dei permessi."
  type        = set(string)
  default     = []
}

locals {
  github_oidc_url = "https://token.actions.githubusercontent.com"
}

resource "aws_iam_openid_connect_provider" "github" {
  count          = var.enable_github_actions && !var.github_oidc_provider_exists ? 1 : 0
  url            = local.github_oidc_url
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_openid_connect_provider" "github" {
  count = var.enable_github_actions && var.github_oidc_provider_exists ? 1 : 0
  url   = local.github_oidc_url
}

resource "aws_iam_role" "github_deploy" {
  count                = var.enable_github_actions ? 1 : 0
  name                 = "aizoon-github-deploy"
  max_session_duration = 3600
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "sts:AssumeRoleWithWebIdentity"
      Principal = {
        Federated = one(concat(
          aws_iam_openid_connect_provider.github[*].arn,
          data.aws_iam_openid_connect_provider.github[*].arn,
        ))
      }
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = "repo:riccardogouthier-all@271604609/AWSZeroTrust-Aizoon@1455328105:environment:aws-lab"
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "github_state" {
  count = var.enable_github_actions ? 1 : 0
  name  = "terraform-state-only"
  role  = aws_iam_role.github_deploy[0].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = aws_s3_bucket.state.arn
        Condition = {
          StringEquals = { "s3:prefix" = "lab/terraform.tfstate" }
        }
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = ["${aws_s3_bucket.state.arn}/lab/terraform.tfstate", "${aws_s3_bucket.state.arn}/lab/terraform.tfstate.tflock"]
      },
      {
        Effect   = "Allow"
        Action   = ["s3:DeleteObject"]
        Resource = "${aws_s3_bucket.state.arn}/lab/terraform.tfstate.tflock"
      },
    ]
  })
}

resource "aws_iam_role_policy" "github_plan" {
  count = var.enable_github_actions ? 1 : 0
  name  = "terraform-plan-read"
  role  = aws_iam_role.github_deploy[0].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "ec2:DescribeAvailabilityZones"
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = "ssm:GetParameter"
        Resource = "arn:aws:ssm:${var.region}::parameter/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
      },
      {
        Effect = "Allow"
        Action = [
          "s3:ListBucket", "s3:GetAccelerateConfiguration", "s3:GetBucketAcl",
          "s3:GetBucketCORS", "s3:GetBucketLocation", "s3:GetBucketLogging",
          "s3:GetBucketObjectLockConfiguration", "s3:GetBucketOwnershipControls",
          "s3:GetBucketPolicy", "s3:GetBucketPolicyStatus", "s3:GetBucketPublicAccessBlock",
          "s3:GetBucketRequestPayment", "s3:GetBucketTagging", "s3:GetBucketVersioning",
          "s3:GetBucketWebsite", "s3:GetEncryptionConfiguration", "s3:GetLifecycleConfiguration",
          "s3:GetReplicationConfiguration",
        ]
        Resource = "arn:aws:s3:::aizoon-personal-logs-${data.aws_caller_identity.current.account_id}"
      },
    ]
  })
}

resource "aws_iam_role_policy_attachment" "github_deploy" {
  for_each   = var.enable_github_actions ? var.github_deploy_policy_arns : toset([])
  role       = aws_iam_role.github_deploy[0].name
  policy_arn = each.value

  lifecycle {
    precondition {
      condition     = startswith(each.value, "arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/")
      error_message = "La policy di deploy deve essere una policy dedicata nello stesso account."
    }
  }
}

output "github_deploy_role_arn" {
  value = one(aws_iam_role.github_deploy[*].arn)
}
