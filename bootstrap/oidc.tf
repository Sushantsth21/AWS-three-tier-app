# OIDC: lets GitHub Actions log in to AWS with a short-lived token,
# so no AWS access keys are ever stored in GitHub.
#
# How a CI run logs in:
#   1. GitHub gives the job a signed token (a JWT) that says
#      "I am repo X, running for event Y".
#   2. The job sends that token to AWS STS (AssumeRoleWithWebIdentity).
#   3. AWS checks the signature against the OIDC provider below, then checks
#      the role's trust policy conditions (aud + sub).
#   4. If both pass, STS returns temporary credentials (valid ~1 hour).
#
# Lives in bootstrap/ so it survives `terraform destroy` of the main project.

locals {
  github_repo = "Sushantsth21/aws-three-tier-app"
  state_key   = "three-tier/terraform.tfstate" # must match key in ../versions.tf
}

# ---------------------------------------------------------------------------
# 1. Trust GitHub as an identity provider (one per AWS account)
# ---------------------------------------------------------------------------

# Tells AWS: "tokens signed by GitHub's OIDC issuer are real".
# If this account already has a GitHub provider, apply fails with
# EntityAlreadyExists: import it or reference it with a data source instead.
resource "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"

  # "Audience": who the token is meant for. GitHub's AWS login action
  # requests tokens with this audience.
  client_id_list = ["sts.amazonaws.com"]

  # No thumbprint_list: AWS verifies GitHub's certificate itself now,
  # so it's optional on this provider version.
}

# ---------------------------------------------------------------------------
# 2. Trust policy: WHO may assume the role
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "github_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    # "Federated" = an outside identity provider, not an AWS user or service.
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    # The token must be meant for AWS STS.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # THE critical check: the token's "sub" (subject) must be THIS repo.
    # Without it, ANY GitHub repo in the world could assume this role.
    # Allowed: pull request runs, and runs on the main branch.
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

# ---------------------------------------------------------------------------
# 3. Permissions: WHAT the role may do once assumed
# ---------------------------------------------------------------------------

# terraform plan only READS AWS (to compare real resources with the code),
# so the AWS-managed read-only policy is enough. CI can't create or delete
# anything.
resource "aws_iam_role_policy_attachment" "read_only" {
  role       = aws_iam_role.github_ci.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

# State access, least privilege:
# - read the state file (plan needs it), but never overwrite it (plan doesn't write state)
# - create and delete ONLY the lock file (use_lockfile = true)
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

# Inline policy: belongs to this role only (not reusable like a managed policy).
resource "aws_iam_role_policy" "state_access" {
  name   = "terraform-state-access"
  role   = aws_iam_role.github_ci.id
  policy = data.aws_iam_policy_document.state_access.json
}

output "github_ci_role_arn" {
  description = "Save as the AWS_ROLE_ARN repository variable in GitHub"
  value       = aws_iam_role.github_ci.arn
}
