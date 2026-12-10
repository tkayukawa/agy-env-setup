terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

# Permission boundary for reader/writer roles (blocks IAM escalation & audit tampering)
data "aws_iam_policy_document" "agent_non_admin_boundary" {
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

# Permission boundary for admin role (allows project/account IAM for Terraform, still blocks org & audit tampering)
data "aws_iam_policy_document" "agent_admin_boundary" {
  statement {
    sid       = "AllowAdminOperationsSubjectToRolePolicies"
    effect    = "Allow"
    actions   = ["*"]
    resources = ["*"]
  }

  statement {
    sid    = "DenyOrgAndAuditTampering"
    effect = "Deny"
    actions = [
      "organizations:*",
      "account:*",
      "cloudtrail:DeleteTrail",
      "cloudtrail:StopLogging",
      "cloudtrail:UpdateTrail",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "agent_non_admin_boundary" {
  name        = "agent-${var.operator_name}-non-admin-boundary"
  description = "Permission boundary preventing IAM escalation and audit tampering for reader/writer AI agent roles."
  policy      = data.aws_iam_policy_document.agent_non_admin_boundary.json
}

resource "aws_iam_policy" "agent_admin_boundary" {
  count       = var.enable_admin_role ? 1 : 0
  name        = "agent-${var.operator_name}-admin-boundary"
  description = "Permission boundary preventing org and CloudTrail tampering for admin AI agent role."
  policy      = data.aws_iam_policy_document.agent_admin_boundary.json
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

resource "aws_iam_role" "agent_reader" {
  name                 = "agent-${var.operator_name}-reader"
  description          = "Short-lived reader / terraform plan role (${var.operator_name})."
  assume_role_policy   = data.aws_iam_policy_document.agent_assume_role.json
  max_session_duration = var.max_session_duration
  permissions_boundary = aws_iam_policy.agent_non_admin_boundary.arn
}

resource "aws_iam_role_policy_attachment" "reader_managed" {
  for_each   = toset(var.reader_policy_arns)
  role       = aws_iam_role.agent_reader.name
  policy_arn = each.value
}

resource "aws_iam_role" "agent_writer" {
  name                 = "agent-${var.operator_name}-writer"
  description          = "Short-lived writer / non-IAM terraform apply role (${var.operator_name})."
  assume_role_policy   = data.aws_iam_policy_document.agent_assume_role.json
  max_session_duration = var.max_session_duration
  permissions_boundary = aws_iam_policy.agent_non_admin_boundary.arn
}

resource "aws_iam_role_policy_attachment" "writer_managed" {
  for_each   = toset(var.writer_policy_arns)
  role       = aws_iam_role.agent_writer.name
  policy_arn = each.value
}

resource "aws_iam_role" "agent_admin" {
  count                = var.enable_admin_role ? 1 : 0
  name                 = "agent-${var.operator_name}-admin"
  description          = "Short-lived admin role (${var.operator_name}) when IAM changes are required."
  assume_role_policy   = data.aws_iam_policy_document.agent_assume_role.json
  max_session_duration = var.max_session_duration
  permissions_boundary = aws_iam_policy.agent_admin_boundary[0].arn
}

resource "aws_iam_role_policy_attachment" "admin_managed" {
  for_each   = var.enable_admin_role ? toset(var.admin_policy_arns) : toset([])
  role       = aws_iam_role.agent_admin[0].name
  policy_arn = each.value
}
