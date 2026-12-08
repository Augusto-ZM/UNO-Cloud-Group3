# Deployment Walkthrough

How to deploy Vaultwarden on AWS from this repository, step by step. Everything runs in **us-east-1**.

The infrastructure is split into three Terraform layers by how long each piece should live:

| Layer | Folder | Lifetime | Creates |
|-------|--------|----------|---------|
| 1. Bootstrap | `bootstrap/` | Run once, never destroy | S3 bucket for Terraform state (versioned, encrypted, TLS-only, public access blocked) |
| 2. Persistent | `persistent/` | Always on (~$0.50/month) | ACM certificate for the domain and `*.domain`, validated through Route 53 |
| 3. Ephemeral | `ephemeral/` | Apply per session, destroy after | VPC, NAT, security groups, RDS, Secrets Manager, IAM roles, EFS, ECS Fargate, ALB, DNS record |

Apply order is 1 → 2 → 3. Destroying layer 3 never touches the certificate, the domain, or the state bucket.

---

## Prerequisites

| Need | Details |
|------|---------|
| AWS account | With IAM Identity Center (or another admin login) and MFA |
| Domain in Route 53 | Register it in **Route 53 → Registered domains**. The hosted zone is created automatically. Verify the registrant email within 15 days. |
| Terraform | Version 1.10 or newer (`terraform version`) |
| AWS CLI | Version 2 (`aws --version`) |
| Git | To clone this repository |

### Log in to AWS

```bash
aws configure sso                 # start URL = your access portal URL, region us-east-1, profile name group3
aws sso login --profile group3
export AWS_PROFILE=group3         # PowerShell: $env:AWS_PROFILE="group3"
aws sts get-caller-identity       # confirm the right account and role
```

> **Windows Git Bash / MSYS2 users:** prefix any AWS CLI command that has an argument starting with `/` (log group names, SSM paths) with `MSYS2_ARG_CONV_EXCL='*'`. Otherwise the shell rewrites the argument into a Windows path.

---

## Step 1: Bootstrap the state bucket (once)

```bash
cd infra/bootstrap
terraform init
terraform apply                   # creates vaultwarden-tfstate-<ACCOUNT_ID>
```

Create the backend config the other layers share:

```bash
cd ..
cp backend.hcl.example backend.hcl
```

Edit `backend.hcl` and set `bucket` to the `state_bucket` output. The file uses S3 native state locking (`use_lockfile = true`), so two people can never apply at the same time.

Bootstrap keeps a **local** state file. Back up `bootstrap/terraform.tfstate` somewhere private; it is never committed.

---

## Step 2: Persistent layer: TLS certificate (once, ~5 minutes)

```bash
cd persistent
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`:

```hcl
domain_name   = "unocloudgroup3.com"   # your Route 53 domain
app_subdomain = "vault"                # app URL becomes vault.<domain>
```

```bash
terraform init -backend-config=../backend.hcl
terraform validate
terraform apply
```

The apply waits 2-10 minutes while ACM validates the certificate through DNS. **Check:** Certificate Manager shows the certificate as **Issued**.

---

## Step 3: Ephemeral layer: the application (every session, ~20 minutes)

```bash
cd ../ephemeral
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`:

```hcl
state_bucket = "vaultwarden-tfstate-<ACCOUNT_ID>"

# Optional: restore vault data from the last session's database snapshot.
# restore_snapshot_id = "vaultwarden-final-xxxxxxxx"
```

To find the latest snapshot:

```bash
aws rds describe-db-snapshots --snapshot-type manual \
  --query "reverse(sort_by(DBSnapshots[?starts_with(DBSnapshotIdentifier,'vaultwarden-final')],&SnapshotCreateTime))[0].DBSnapshotIdentifier" \
  --output text
```

Leave `restore_snapshot_id` out for a fresh, empty database.

Deploy:

```bash
terraform init -backend-config=../backend.hcl
terraform validate
terraform plan -out=session.tfplan      # expect about 63 to add, 0 to destroy
terraform apply session.tfplan
```

The outputs include `app_url`, the database endpoint, and the IDs of every major resource.

---

## Step 4: Verify the deployment

Allow 2-3 minutes after the apply for the container to start and pass its health checks.

| Check | How | Expected |
|-------|-----|----------|
| Container running | `aws ecs describe-services --cluster vaultwarden --services vaultwarden --query "services[0].[runningCount,desiredCount]"` | `[1, 1]` |
| Load balancer target | EC2 → Target groups → `vaultwarden-tg` → Targets | `healthy` |
| App reachable | Open the `app_url` output in a browser | Vaultwarden login page over HTTPS |
| HTTP redirect | Open `http://vault.<domain>` | Redirects to HTTPS |
| Database private | RDS → `vaultwarden-db` | Publicly accessible: **No** |
| Logs | CloudWatch → Logs → Log Management → `/ecs/vaultwarden` | Startup lines and `200 OK` requests |

---

## Step 5: Create the first user

Public signups are disabled, so users join by admin invitation.

1. Get the admin token:
   ```bash
   aws secretsmanager get-secret-value --secret-id vaultwarden/admin-token --query SecretString --output text
   ```
2. Open `https://vault.<domain>/admin` and paste the token.
3. **Users → Invite User** → enter the email address.
4. On the main page, click **Create account** with the same email and choose a master password.

Email (SMTP) is not configured, so invited users register directly. There is no password-reset email: keep the master password safe.

---

## Step 6: Connect the Bitwarden apps

Any official Bitwarden client works against this server:

1. Install the **Bitwarden** browser extension, desktop app, or mobile app.
2. On the login screen, change **Logging in on** to **Self-hosted**.
3. Server URL: `https://vault.<domain>` → Save.
4. Log in. Items saved in the web vault appear in the app.

---

## Step 7: Tear down (end of every session)

```bash
terraform output -raw db_final_snapshot_id    # save this: next session's restore_snapshot_id
terraform destroy                             # ~10-15 minutes
```

Destroy writes a final database snapshot first, so accounts and vault items survive. Confirm hourly billing stopped:

```bash
aws ec2 describe-nat-gateways --filter Name=state,Values=available --query "NatGateways[].NatGatewayId"
```

Expected: `[]`.

**What survives a teardown:** accounts and vault items (restored from the snapshot). **What does not:** EFS is part of this layer, so the login signing key and any attachments are recreated. Users simply log in again.

---

## Cost

| State | Cost |
|-------|------|
| Ephemeral layer running | About $0.11 per hour (NAT gateway, load balancer, RDS db.t4g.micro, Fargate 0.25 vCPU / 0.5 GB) |
| Ephemeral layer destroyed | About $0.50 per month (hosted zone), plus pennies for the state bucket and snapshots |
| Domain | Yearly registration fee, depending on the TLD |

Delete old `vaultwarden-final-*` snapshots you no longer need (RDS → Snapshots → Manual).

---

## Troubleshooting

| Symptom | Cause | Fix |
|---------|-------|-----|
| `ExpiredToken` | SSO session timed out | `aws sso login --profile group3` |
| `Error acquiring the state lock` | Someone else is applying | Wait for them to finish |
| `Unable to find remote state` | Persistent layer not applied, or wrong bucket name | Check `state_bucket` in `terraform.tfvars` |
| `secret ... is scheduled for deletion` | Leftover from an interrupted destroy | `aws secretsmanager delete-secret --secret-id vaultwarden/database-url --force-delete-without-recovery` (same for `vaultwarden/admin-token`) |
| Browser shows 503 | Container not healthy yet | Wait 2-3 minutes; then check `/ecs/vaultwarden` logs |
| `CannotPullContainerError` in ECS | Image tag does not exist | Set `vaultwarden_image` to a valid `vaultwarden/server` tag |
| Log group or SSM path "not found" in Git Bash | Shell rewrote the leading `/` | Prefix the command with `MSYS2_ARG_CONV_EXCL='*'` |

---

## Security scan

```bash
pip install checkov
checkov -d infra --framework terraform
```

Every intentionally skipped check has a `#checkov:skip=<ID>:<reason>` comment in the code.

---

## Code map

| File | Contents |
|------|----------|
| `ephemeral/network.tf` | VPC, 6 subnets (3 tiers × 2 AZs), internet gateway, NAT gateway, route tables |
| `ephemeral/security_groups.tf` | ALB, ECS, RDS, and EFS security groups and their rules |
| `ephemeral/rds.tf` | PostgreSQL 16, parameter group forcing TLS, final snapshot on destroy |
| `ephemeral/secrets.tf` | Generated database URL and admin token in Secrets Manager |
| `ephemeral/iam.tf` | Permissions boundary, ECS execution role, ECS task role |
| `ephemeral/efs.tf` | Encrypted file system, access point (uid 1000), task role EFS policy |
| `ephemeral/ecs.tf` | Cluster, task definition, service, log group |
| `ephemeral/alb.tf` | Load balancer, HTTPS and redirect listeners, target group, DNS alias |
