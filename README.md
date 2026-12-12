# Highly available three-tier web app on AWS

A web app that keeps running when one AWS data center (Availability Zone) goes down. Built entirely in Terraform and checked on every pull request by GitHub Actions, which logs into AWS with OIDC (no stored keys).

## Problem

If an app runs on one server in one Availability Zone (AZ), that single server or AZ failing takes the whole site down. This project spreads every tier across **2 AZs**:
- the load balancer sends traffic only to healthy servers,
- the Auto Scaling group replaces servers that fail,
- the database keeps a standby copy in the other AZ and fails over automatically.

## Architecture

```mermaid
flowchart TB
    user([User])

    subgraph cdn[Global edge]
        cf[CloudFront]
    end
    s3[(S3 bucket<br/>static files, private)]

    subgraph vpc[VPC 10.0.0.0/16]
        igw[Internet gateway]

        subgraph az1[AZ 1]
            pub1[Public subnet<br/>ALB node]
            app1[App subnet<br/>EC2 t3.micro]
            db1[(DB subnet<br/>RDS primary)]
        end

        subgraph az2[AZ 2]
            pub2[Public subnet<br/>ALB node]
            app2[App subnet<br/>EC2 t3.micro]
            db2[(DB subnet<br/>RDS standby)]
        end

        s3ep[S3 gateway endpoint]
    end

    cw[CloudWatch alarms] --> sns[SNS] --> email([Email alert])

    user -->|HTTPS| cf -->|OAC, signed requests| s3
    user -->|HTTP :80| igw --> pub1 & pub2
    pub1 & pub2 -->|:80| app1 & app2
    app1 & app2 -->|:5432| db1
    db1 -. sync replication .-> db2
    app1 & app2 -->|dnf packages| s3ep
```

| Tier | What runs there | Reachable from |
|---|---|---|
| Public | Application Load Balancer | the internet, port 80 |
| App (private) | Auto Scaling group, 2–4 EC2 instances running Apache | the ALB only |
| DB (private) | RDS PostgreSQL 16, Multi-AZ | the app tier only, port 5432 |
| Edge | CloudFront in front of a private S3 bucket | the internet, HTTPS |

## Design decisions

- **No NAT gateway.** App servers only need package repos, and Amazon Linux 2023 repos live in S3. A free S3 gateway endpoint covers that, saving ~$65/month for 2 NATs.
- **Security groups chained by reference.** `internet → alb:80 → app:80 → db:5432`. Each tier only accepts traffic from the tier in front of it, not from an IP range. No SSH (port 22) at all.
- **IMDSv2 required.** Blocks SSRF attacks from stealing the instance's IAM role credentials through the metadata service.
- **ELB health checks on the ASG.** The ASG replaces an instance when the app stops answering `/health`, not just when the VM dies.
- **RDS Multi-AZ.** A synchronous standby in the other AZ. On failure, AWS flips the DNS endpoint to the standby (about 1–2 minutes) with no code change.
- **Managed DB password.** `manage_master_user_password` stores the password in Secrets Manager, so it never appears in code or state.
- **CloudFront + Origin Access Control.** The S3 bucket is fully private. Only this one distribution can read it (bucket policy checks `AWS:SourceArn`).
- **AMI from an SSM parameter.** Always gets the latest Amazon Linux 2023 without hard-coding an AMI ID.
- **OIDC for CI.** GitHub gets short-lived AWS credentials (about 1 hour), and only for this repo's pull requests and `main` branch.

## Security

Every pull request runs [checkov](https://www.checkov.io/) (about 1,000 security rules) and [tflint](https://github.com/terraform-linters/tflint). Current result: **151 passed, 0 failed, 33 skipped**. New findings fail the PR.

Every skipped check has a short reason next to it in the code (`#checkov:skip=ID:reason`). The main trade-offs, made on purpose for a lab:
- **No HTTPS on the ALB.** That needs a domain and an ACM certificate. CloudFront serves HTTPS for the static site.
- **No WAF.** It costs ~$5+/month.
- **No deletion protection.** The stack is destroyed after every session.
- **No access logs or VPC flow logs yet.** See "What I'd add next".

## Cost (us-east-1, approximate)

| Resource | Per hour | Per month if left on |
|---|---|---|
| ALB (+ 2 public IPv4 addresses) | ~$0.033 | ~$24 |
| 2× EC2 t3.micro | ~$0.021 | ~$15 |
| RDS db.t4g.micro **Multi-AZ** + 20 GB gp3 | ~$0.038 | ~$28 |
| CloudFront, S3, CloudWatch logs | pennies | < $1 |
| CloudWatch alarms (4), SNS email, S3 gateway endpoint | free | free |
| **Total** | **~$0.09** | **~$68** |

I never leave it running: one apply–test–destroy session costs about **$0.10–0.20**. The only thing that stays up is the Terraform state bucket (a few cents a month).

Biggest saving already made: no NAT gateways (~$65/month for two).

## How to run

Prerequisites: Terraform ≥ 1.10 and AWS credentials for your account.

**One time: create the state bucket and the CI role**
```bash
cd bootstrap
terraform init
terraform apply
```
Put the bucket name from the output into the `backend "s3"` block in `versions.tf`.

**Each session**
```bash
terraform init
terraform apply          # ~15 min, mostly RDS Multi-AZ
```
Create `terraform.tfvars` (gitignored) with `alert_email = "you@example.com"`, then click the SNS confirmation email.

**Test it**
- Open `http://<alb_dns_name>` and refresh. The page shows which AZ answered.
- Open `https://<cdn_domain_name>/hello.html` to see the static file through CloudFront.

## Teardown

```bash
terraform destroy
```
Run this at the end of **every** session. The state bucket in `bootstrap/` is not removed (`prevent_destroy`), so your state survives.

## CI

`.github/workflows/terraform.yml` runs on every pull request to `main`:

1. **checks** (no AWS login): `terraform fmt -check`, `validate`, `tflint`, `checkov`
2. **plan**: logs into AWS with OIDC (read-only role) and runs `terraform plan`

There's no `apply` in CI on purpose: this stack is built and destroyed by hand each session.

## What I'd add next

- A custom domain + ACM certificate → HTTPS on the ALB
- AWS WAF on the ALB and CloudFront
- VPC flow logs, plus ALB and CloudFront access logs
- A customer-managed KMS key so the SNS topic can be encrypted
- An `apply` job on merge to `main`, with a manual approval step

## Lessons learned

**The OIDC login that wouldn't work.** CI kept failing with `Not authorized to perform sts:AssumeRoleWithWebIdentity`, even though the trust policy looked right. There were two causes:
1. The `sub` check is case-sensitive. My repo is `AWS-three-tier-app`, but the policy said `aws-three-tier-app`.
2. Fixing the case still failed. Repos created after July 15, 2026 send GitHub's newer *immutable* `sub` claim with owner and repo IDs: `repo:OWNER@OWNER_ID/REPO@REPO_ID:...`. I looked up the IDs with the GitHub API and updated the trust policy. Then the plan went green.

What I took from it: when auth fails, compare the exact token claim to the exact policy string, character by character.

Other things I learned:
- Terraform decides creation order from references between resources, not from file order.
- Renaming a resource label means updating every reference to it (and a `moved` block if it's already deployed).
- An AWS-managed KMS key isn't always the safe default. `alias/aws/sns` would have silently stopped CloudWatch from sending alarm emails.
