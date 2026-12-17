data "aws_iam_policy_document" "github_actions_assume_role" {
  count = var.github_oidc_provider_arn == "" ? 0 : 1
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [var.github_oidc_provider_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:FahmiNad-CipherSlinger/devops-assessment:environment:production"]
    }
  }
}

resource "aws_iam_role" "github_actions" {
  count              = var.github_oidc_provider_arn == "" ? 0 : 1
  name               = "devops-assessment-github-actions"
  assume_role_policy = data.aws_iam_policy_document.github_actions_assume_role[0].json
}

data "aws_iam_policy_document" "github_actions_deploy" {
  count = var.github_oidc_provider_arn == "" ? 0 : 1
  statement {
    sid     = "SendDeploymentCommand"
    effect  = "Allow"
    actions = ["ssm:SendCommand"]
    resources = [
      "arn:aws:ssm:\${var.aws_region}::document/AWS-RunShellScript",
      "arn:aws:ec2:\${var.aws_region}:\${data.aws_caller_identity.current.account_id}:instance/*"
    ]
  }
  statement {
    sid       = "ReadCommandStatus"
    effect    = "Allow"
    actions   = ["ssm:GetCommandInvocation", "ssm:ListCommandInvocations", "ssm:ListCommands"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "github_actions_deploy" {
  count  = var.github_oidc_provider_arn == "" ? 0 : 1
  name   = "devops-assessment-ssm-deploy"
  role   = aws_iam_role.github_actions[0].id
  policy = data.aws_iam_policy_document.github_actions_deploy[0].json
}
