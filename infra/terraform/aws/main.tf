terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

data "aws_iam_policy_document" "agent_boundary" {
  statement {
    sid       = "AllowGeneralOperationsSubjectToRolePolicies"
    effect    = "Allow"
    actions   = ["*"]
    resources = ["*"]
  }

  statement {
    sid    = "DenyPrivilegeEscalationAndOrgTampering"
    effect = "Deny"
    actions = [
      "iam:*",
      "organizations:*",
      "account:*",
      "cloudtrail:DeleteTrail",
      "cloudtrail:StopLogging",
      "cloudtrail:UpdateTrail",
      "kms:ScheduleKeyDeletion",
      "kms:DisableKey",
    ]
    resources = ["*"]
  }

  dynamic "statement" {
    for_each = length(var.allowed_regions) > 0 ? [1] : []
    content {
      sid       = "DenyDisallowedRegions"
      effect    = "Deny"
      actions   = ["*"]
      resources = ["*"]
      condition {
        test     = "StringNotEquals"
        variable = "aws:RequestedRegion"
        values   = var.allowed_regions
      }
    }
  }
}

resource "aws_iam_policy" "agent_boundary" {
  name        = "${var.name_prefix}-ai-agent-boundary"
  description = "Permission boundary preventing IAM escalation and audit tampering by AI agent roles."
  policy      = data.aws_iam_policy_document.agent_boundary.json
}

data "aws_iam_policy_document" "agent_assume_role" {
  statement {
    sid     = "AllowOperatorAssumeWithSourceIdentity"
    effect  = "Allow"
    actions = ["sts:AssumeRole", "sts:SetSourceIdentity"]

    principals {
      type        = "AWS"
      identifiers = var.trusted_principal_arns
    }

    condition {
      test     = "StringLike"
      variable = "sts:SourceIdentity"
      values   = ["agy-*"]
    }

    dynamic "condition" {
      for_each = var.require_mfa ? [1] : []
      content {
        test     = "Bool"
        variable = "aws:MultiFactorAuthPresent"
        values   = ["true"]
      }
    }
  }
}

resource "aws_iam_role" "agent_readonly" {
  name                 = "${var.name_prefix}-ai-agent-readonly"
  description          = "Short-lived read-only / terraform plan role for AI agents."
  assume_role_policy   = data.aws_iam_policy_document.agent_assume_role.json
  max_session_duration = var.max_session_duration
  permissions_boundary = aws_iam_policy.agent_boundary.arn
}

resource "aws_iam_role_policy_attachment" "readonly_managed" {
  for_each   = toset(var.readonly_policy_arns)
  role       = aws_iam_role.agent_readonly.name
  policy_arn = each.value
}

resource "aws_iam_role" "agent_deployer" {
  name                 = "${var.name_prefix}-ai-agent-dev-deployer"
  description          = "Short-lived scoped deployer / terraform apply role for AI agents in non-prod."
  assume_role_policy   = data.aws_iam_policy_document.agent_assume_role.json
  max_session_duration = var.max_session_duration
  permissions_boundary = aws_iam_policy.agent_boundary.arn
}

resource "aws_iam_role_policy_attachment" "deployer_managed" {
  for_each   = toset(var.deployer_policy_arns)
  role       = aws_iam_role.agent_deployer.name
  policy_arn = each.value
}
