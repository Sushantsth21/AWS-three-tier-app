

locals {
  # Repos created after July 15, 2026 get GitHub's "immutable" sub claim:
  #   repo:OWNER@OWNER_ID/REPO@REPO_ID:<context>
  # IDs from https://api.github.com/repos/Sushantsth21/AWS-three-tier-app
  # They never change, even if the repo is renamed, so a renamed or
  # re-created repo with the same name can't take over this role.
  github_repo = "Sushantsth21@144493504/AWS-three-tier-app@1460850279"
  state_key   = "three-tier/terraform.tfstate" # must match key in ../versions.tf
}


resource "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"


  client_id_list = ["sts.amazonaws.com"]

}


data "aws_iam_policy_document" "github_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]


    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }


    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }


    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "repo:${local.github_repo}:pull_request",
        "repo:${local.github_repo}:ref:refs/heads/main",
      ]
    }
  }
}

resource "aws_iam_role" "github_ci" {
  name               = "three-tier-github-ci"
  description        = "Assumed by GitHub Actions (OIDC) to run terraform plan"
  assume_role_policy = data.aws_iam_policy_document.github_trust.json
}


resource "aws_iam_role_policy_attachment" "read_only" {
  role       = aws_iam_role.github_ci.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}


data "aws_iam_policy_document" "state_access" {
  statement {
    sid       = "ListStateBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.tfstate.arn]
  }

  statement {
    sid       = "ReadState"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.tfstate.arn}/${local.state_key}"]
  }

  statement {
    sid       = "ManageLockFile"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.tfstate.arn}/${local.state_key}.tflock"]
  }
}

resource "aws_iam_role_policy" "state_access" {
  name   = "terraform-state-access"
  role   = aws_iam_role.github_ci.id
  policy = data.aws_iam_policy_document.state_access.json
}

output "github_ci_role_arn" {
  description = "Save as the AWS_ROLE_ARN repository variable in GitHub"
  value       = aws_iam_role.github_ci.arn
}
