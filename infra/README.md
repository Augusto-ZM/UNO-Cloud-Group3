# Infrastructure (Terraform)

Owner: Augusto (security and infrastructure). Region: **us-east-1** only.

| Layer | Folder | Lifetime | Contents |
|-------|--------|----------|----------|
| Bootstrap | `bootstrap/` | Run once, never destroy | S3 state bucket (versioned, encrypted, TLS-only, public access blocked) |
| Persistent | `persistent/` | All semester (~$0.50/mo) | Route 53 zone lookup, ACM certificate (apex + wildcard) |
| Ephemeral | `ephemeral/` | Apply per session, destroy after | VPC, subnets, NAT, security groups, RDS, Secrets Manager, IAM roles + boundary |

State locking uses S3 native lockfiles (`use_lockfile = true`), so two people cannot apply at once.

## 0. One-time console steps

1. **Identity Center:** AWS accounts → select the account → Assign users or groups → `Admins` → `AdministratorAccess`.
2. **Domain:** Route 53 → Register domain. Verify the registrant email within 15 days. The hosted zone is created automatically.
3. **CLI login** (each person):
   ```bash
   aws configure sso          # SSO start URL = access portal URL, region us-east-1, profile name: group3
   aws sso login --profile group3
   export AWS_PROFILE=group3  # PowerShell: $env:AWS_PROFILE="group3"
   aws sts get-caller-identity
   ```

Requires Terraform >= 1.10 and AWS CLI v2.

## 1. Bootstrap (once)

```bash
cd infra/bootstrap
terraform init
terraform apply
cp ../backend.hcl.example ../backend.hcl   # paste the state_bucket output into it
```

Bootstrap keeps local state. Keep `bootstrap/terraform.tfstate` safe (not in Git). The bucket has `prevent_destroy`.

## 2. Persistent (once, ~5 min for certificate validation)

```bash
cd infra/persistent
cp terraform.tfvars.example terraform.tfvars   # set domain_name
terraform init -backend-config=../backend.hcl
terraform fmt -check && terraform validate
terraform apply
```

## 3. Ephemeral (every work session, ~10-15 min, mostly RDS)

Post in Discord first.

```bash
cd infra/ephemeral
cp terraform.tfvars.example terraform.tfvars   # set state_bucket
terraform init -backend-config=../backend.hcl
terraform fmt -check && terraform validate
terraform plan -out=session.tfplan
terraform apply session.tfplan
```

**Check it worked**

- `terraform output` lists subnets, security groups, secret ARNs, and role ARNs.
- RDS console: `vaultwarden-db` shows Publicly accessible = No.
- Secrets Manager: `vaultwarden/database-url` and `vaultwarden/admin-token` exist.

## 4. End of session (always)

```bash
terraform output -raw db_final_snapshot_id   # save it: next session's restore_snapshot_id
terraform destroy
```

Next session, put the saved ID into `terraform.tfvars` as `restore_snapshot_id` to restore the vault data. Test the restore once before Oct 22.

Running cost is about $0.07/hour (NAT gateway plus RDS) before the ALB is added. Old final snapshots cost about $0.095/GB-month, so delete the ones you no longer need.

## Handoff to Aleksey (ECS, EFS, ALB)

Add `ecs.tf`, `efs.tf`, and `alb.tf` inside `ephemeral/`, then reference resources directly:

| Need | Use |
|------|-----|
| ALB subnets / SG | `aws_subnet.public`, `aws_security_group.alb` |
| Task + EFS subnets | `aws_subnet.private` |
| Task SG / EFS SG | `aws_security_group.ecs`, `aws_security_group.efs` |
| Container port | `var.container_port` (8080). Set env `ROCKET_PORT=8080`. |
| Secrets | `secrets` block: `DATABASE_URL` → `aws_secretsmanager_secret.database_url.arn`, `ADMIN_TOKEN` → `aws_secretsmanager_secret.admin_token.arn` |
| Roles | `execution_role_arn = aws_iam_role.execution.arn`, `task_role_arn = aws_iam_role.task.arn` |
| Certificate / DNS | `local.persistent.certificate_arn`, `local.persistent.zone_id`, `local.persistent.app_fqdn` |

Rules the permissions boundary enforces:

- The log group must be named `/ecs/vaultwarden...` and created in Terraform with 30-day retention. The roles cannot create log groups themselves.
- EFS access: add an `aws_iam_role_policy` on `aws_iam_role.task` allowing `elasticfilesystem:ClientMount` and `ClientWrite` on your file system ARN.
- New IAM roles must be named `vaultwarden-*` and use `permissions_boundary = aws_iam_policy.boundary.arn`.
- Decide whether EFS lives in `persistent/`, so the signing key and attachments survive teardown, or in `ephemeral/`.

## Security scan

```bash
pip install checkov
checkov -d infra --framework terraform
```

Current result: 158 passed, 0 failed, 21 skipped. Each skip has a `#checkov:skip` comment giving the reason, and most point to the Nov 5 and Nov 12 hardening work.
