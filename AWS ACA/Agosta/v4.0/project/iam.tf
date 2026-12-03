# Ruoli dedicati all'account personale: nessuna dipendenza da LabRole del Learner Lab.
resource "aws_iam_role" "host" {
  for_each = local.hosts
  name     = each.key == "waf" ? var.instance_profile : "${var.instance_profile}-${each.key}"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "ec2.amazonaws.com" } }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  for_each   = local.hosts
  role       = aws_iam_role.host[each.key].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "host_telemetry" {
  for_each = local.hosts
  name     = "publish-node-telemetry"
  role     = aws_iam_role.host[each.key].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Action    = "cloudwatch:PutMetricData"
        Resource  = "*"
        Condition = { StringEquals = { "cloudwatch:namespace" = "AizoonLab" } }
      },
      {
        Effect   = "Allow"
        Action   = ["logs:DescribeLogGroups", "ec2:DescribeTags"]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = "logs:DescribeLogStreams"
        Resource = concat(
          ["${aws_cloudwatch_log_group.system.arn}:*"],
          each.key == "web" ? [] : ["${aws_cloudwatch_log_group.blue_sessions.arn}:*"],
        )
      },
      {
        Effect = "Allow"
        Action = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = concat(
          ["${aws_cloudwatch_log_group.system.arn}:log-stream:${each.key}/*"],
          each.key == "web" ? [] : ["${aws_cloudwatch_log_group.blue_sessions.arn}:log-stream:*"],
        )
      },
    ]
  })
}

resource "aws_iam_role_policy" "host_parameter_store_boundary" {
  for_each = local.hosts
  name     = "deny-parameter-store-data-read"
  role     = aws_iam_role.host[each.key].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Deny"
      Action   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath", "ssm:GetParameterHistory"]
      Resource = "*"
    }]
  })
}

resource "aws_iam_instance_profile" "host" {
  for_each = local.hosts
  name     = aws_iam_role.host[each.key].name
  role     = aws_iam_role.host[each.key].name
}

# Preserve the existing profile as the WAF profile when migrating a deployed stack.
moved {
  from = aws_iam_role.host
  to   = aws_iam_role.host["waf"]
}

moved {
  from = aws_iam_role_policy_attachment.ssm
  to   = aws_iam_role_policy_attachment.ssm["waf"]
}

moved {
  from = aws_iam_role_policy.host_parameter_store_boundary
  to   = aws_iam_role_policy.host_parameter_store_boundary["waf"]
}

moved {
  from = aws_iam_instance_profile.host
  to   = aws_iam_instance_profile.host["waf"]
}

resource "aws_iam_role" "backup" {
  name = var.backup_role_name
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "backup.amazonaws.com" } }]
  })
}

resource "aws_iam_role_policy_attachment" "backup" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "restore" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
}
