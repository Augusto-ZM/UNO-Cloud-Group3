# Group 3 Team Guide: Git, GitHub, and Terraform

How we work on the Vaultwarden AWS project. Read this once, then keep it open while you work.

- **Repo:** `github.com/Augusto-ZM/UNO-Cloud-Group3`
- **AWS region:** `us-east-1` (N. Virginia) only
- **Terraform code:** `infra/` (details in `infra/README.md`)

---

## Contents

1. [The 7 team rules](#1-the-7-team-rules)
2. [How branches work](#2-how-branches-work)
3. [One-time setup](#3-one-time-setup)
4. [Daily Git workflow](#4-daily-git-workflow)
5. [Opening a pull request](#5-opening-a-pull-request)
6. [Terraform work session](#6-terraform-work-session)
7. [Command cheat sheet](#7-command-cheat-sheet)
8. [Troubleshooting](#8-troubleshooting)

---

## 1. The 7 team rules

1. **Never commit directly to `main` or `develop`.** Work on your own branch and merge into `develop` through a pull request.
2. **Never use `git push --force`.** It can erase teammates' work.
3. **Never commit secrets or state.** Check `git status` before every commit. Stop if you see `.tfstate`, `.tfvars`, `backend.hcl`, `.env`, or key files.
4. **All AWS changes go through Terraform.** Use the console only to look. Hand edits get overwritten and cause drift.
5. **Post in Discord before `terraform apply` or `terraform destroy`.** Only one person applies at a time.
6. **Destroy the ephemeral layer at the end of every session.** It bills by the hour.
7. **Use region `us-east-1` only.**

---

## 2. How branches work

A **branch** is your own copy of the code. You can change anything in it without affecting anyone else.

```
main ────────●───────────────────────────●──────   (milestone releases)
              \                         /
develop ───────●───●───●───●───●───●───┘           (integration)
                 \         /         \
augusto/infra     ●───●───┘           \
                                      \
aleksey/ecs                            ●───●───┘
```

- **`main`** is stable milestone releases only. **Nobody commits to it, and nobody opens a feature PR into it.** `develop` is merged into `main` only for a milestone (for example, before each Task submission), through a pull request a teammate reviews.
- **`develop`** is the integration branch. Reviewed feature work lands here.
- **Your branch** (`yourname/topic`) is where you work. Create it from `develop`. Make as many commits as you want there.
- When your work is ready, open a **pull request (PR)** into `develop`. A teammate reviews it, then it merges into `develop`.
- Everyone then **pulls** the updated `develop` to stay current.

### Branch naming

Use `yourname/topic`:

| Person | Example branches |
|--------|------------------|
| Augusto | `augusto/infra`, `augusto/waf` |
| Aleksey | `aleksey/ecs`, `aleksey/alb` |
| Kyle | `kyle/readme`, `kyle/threat-model` |

The `/` is just part of the name. One branch per task is ideal, but one branch per person also works for this project.

### Why we do this

- `main` always works, so nobody pulls broken code.
- Every change gets a second pair of eyes before it lands.
- If something breaks, it's easy to see which change caused it.

---

## 3. One-time setup

Do this once per computer. Commands assume **Git Bash** on Windows (or Terminal on Mac).

### 3.1 Install tools

| Tool | Windows (PowerShell) | Check (Git Bash) |
|------|----------------------|------------------|
| Git | Download from git-scm.com (includes Git Bash) | `git --version` |
| Terraform 1.10+ | `winget install --id Hashicorp.Terraform -e` | `terraform version` |
| AWS CLI v2 | `winget install --id Amazon.AWSCLI -e` | `aws --version` |

Close and reopen Git Bash after installing.

### 3.2 Set your Git identity

Use the email on your GitHub account:

```bash
git config --global user.name "Your Name"
git config --global user.email "you@example.com"
```

### 3.3 Accept the GitHub invite

Check your email for the collaborator invite to `UNO-Cloud-Group3` and accept it.

### 3.4 Clone the repo

```bash
mkdir -p /c/dev
cd /c/dev
git clone https://github.com/Augusto-ZM/UNO-Cloud-Group3.git
cd UNO-Cloud-Group3
```

### 3.5 Log in to AWS (Identity Center)

You need your Identity Center invite accepted, with MFA set up. Ask Augusto for the **access portal URL**.

```bash
aws configure sso
```

| Prompt | Answer |
|--------|--------|
| SSO session name | `UNOGroup3` |
| SSO start URL | the access portal URL (ends in `/start`) |
| SSO region | `us-east-1` |
| SSO registration scopes | press Enter |
| *(browser opens: sign in and approve)* | |
| Account / role | the only account / `AdministratorAccess` |
| Default client Region | `us-east-1` |
| CLI default output format | `json` |
| Profile name | `group3` |

Make the profile automatic in every Git Bash window:

```bash
echo 'export AWS_PROFILE=group3' >> ~/.bashrc
source ~/.bashrc
aws sts get-caller-identity
```

The `Arn` should contain `AWSReservedSSO_AdministratorAccess`.

> Use `export` in Git Bash. In PowerShell the equivalent is `$env:AWS_PROFILE="group3"`.

### 3.6 Create your local config files (never committed)

```bash
cd infra
cp backend.hcl.example backend.hcl
```

Edit `backend.hcl` and set the bucket name: `vaultwarden-tfstate-<ACCOUNT_ID>` (ask Augusto, or see the pinned message in Discord).

```bash
cd ephemeral
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars` and set the same `state_bucket` value.

### 3.7 Initialize Terraform

```bash
terraform init -backend-config=../backend.hcl
```

You should see `Terraform has been successfully initialized!`

### 3.8 Create your branch

```bash
cd /c/dev/UNO-Cloud-Group3
git checkout develop
git pull
git checkout -b yourname/topic
git push -u origin yourname/topic
```

Setup is done.

---

## 4. Daily Git workflow

### Start of every work session

```bash
cd /c/dev/UNO-Cloud-Group3
git checkout develop
git pull                          # get everyone's merged work
git checkout yourname/topic
git merge develop                 # bring that work into your branch
```

### While you work

Edit files in VS Code. Save often.

### Save your work (commit and push)

```bash
git status                        # what changed? any secrets? STOP if yes
git add .
git commit -m "Short description of what you changed"
git push
```

Good commit messages say **what** changed:
- `Add ECS task definition for Vaultwarden`
- `Fix ALB security group port`
- not `stuff` or `update`

### Which branch am I on?

The Git Bash prompt shows it in parentheses:

```
azorr@BlueFrog MINGW64 /c/dev/UNO-Cloud-Group3 (augusto/infra)
```

---

## 5. Opening a pull request

When a piece of work is ready for `develop`:

1. Push your latest commits: `git push`
2. Go to `github.com/Augusto-ZM/UNO-Cloud-Group3`
3. Click the yellow **Compare & pull request** banner, or go to **Pull requests → New pull request**.
4. Set **base: `develop`** ← **compare: `yourname/topic`**
5. Write a title and a short description: what changed, and how you tested it.
6. On the right, under **Reviewers**, pick a teammate.
7. Click **Create pull request**.

### Reviewing a teammate's PR

1. Open the PR → **Files changed** tab.
2. Read the changes. Comment on any line by clicking the `+` beside it.
3. Click **Review changes** → **Approve** (or **Request changes**) → **Submit**.

### Merging

After approval, the author clicks **Merge pull request** → **Confirm merge**. Then tell the team in Discord so everyone runs `git pull` on `develop`.

### Releasing to main (milestones)

`develop` is merged into `main` only for milestones, for example before each Task submission.

1. Open a pull request with **base: `main`** ← **compare: `develop`**.
2. A teammate reviews it.
3. After approval, merge, then tell the team in Discord.

### Merge conflicts

A conflict means two people changed the same lines. Git marks them like this:

```
<<<<<<< HEAD
your version
=======
their version
>>>>>>> develop
```

Keep the correct lines, delete the three marker lines, save, then:

```bash
git add <file>
git commit -m "Resolve merge conflict"
git push
```

Not sure? Ask in Discord before guessing.

---

## 6. Terraform work session

### The three layers

| Layer | Folder | Who runs it | When |
|-------|--------|-------------|------|
| Bootstrap | `infra/bootstrap/` | Augusto only | Already done. **Never destroy.** |
| Persistent | `infra/persistent/` | Augusto only | Already done. Stays up all semester. |
| Ephemeral | `infra/ephemeral/` | **Anyone** | Apply at the start of a session, destroy at the end |

Everyone works in **`infra/ephemeral/`**. App code (ECS, EFS, ALB) goes in that folder too.

### Start a session

Run `terraform apply` from an up-to-date `develop` branch, or from a feature branch created from it. Never apply from `main`. An apply from `main` can destroy resources that exist only on `develop`.

Post in Discord first: *"Applying ephemeral."*

```bash
cd /c/dev/UNO-Cloud-Group3/infra/ephemeral
aws sts get-caller-identity       # token expired? run: aws sso login
git pull
```

Find the latest database snapshot so the vault data comes back:

```bash
aws rds describe-db-snapshots --snapshot-type manual \
  --query "reverse(sort_by(DBSnapshots[?starts_with(DBSnapshotIdentifier,'vaultwarden-final')],&SnapshotCreateTime))[0].DBSnapshotIdentifier" \
  --output text
```

Put that ID in `terraform.tfvars`:

```hcl
state_bucket        = "vaultwarden-tfstate-<ACCOUNT_ID>"
restore_snapshot_id = "vaultwarden-final-xxxxxxxx"
```

Then build:

```bash
terraform fmt -recursive
terraform validate
terraform plan -out=session.tfplan   # read it: anything unexpected being destroyed?
terraform apply session.tfplan       # ~15 minutes
terraform output                     # IDs, ARNs, endpoints
```

### End a session (always)

```bash
terraform output -raw db_final_snapshot_id    # post this ID in Discord
terraform destroy                             # type yes, ~10-15 minutes
```

Confirm billing stopped:

```bash
aws ec2 describe-nat-gateways --filter Name=state,Values=available --query "NatGateways[].NatGatewayId"
```

Expected: `[]`. Post in Discord: *"Ephemeral destroyed. Snapshot: vaultwarden-final-xxxxxxxx."*

### Where to see resources in the console

The project uses **no EC2 instances**. Look here instead (region: N. Virginia):

| Resource | Console |
|----------|---------|
| Network | VPC → Your VPCs → `vaultwarden-vpc` |
| Database | RDS → Databases → `vaultwarden-db` |
| Backups | RDS → Snapshots → Manual |
| Secrets | Secrets Manager |
| Roles | IAM → Roles → `vaultwarden-*` |
| Container (later) | ECS → Clusters |
| Domain / DNS | Route 53 |
| Certificate | Certificate Manager |

The VPC with `172.31.0.0/16` is the AWS default VPC. It's not ours; leave it alone.

---

## 7. Command cheat sheet

### Git

| Command | What it does |
|---------|--------------|
| `git status` | Shows what changed and which branch you're on |
| `git checkout main` | Switches to `main` (milestone releases) |
| `git checkout develop` | Switches to `develop` |
| `git checkout yourname/topic` | Switches to your branch |
| `git checkout -b yourname/new-topic` | Creates a new branch and switches to it |
| `git pull` | Downloads the latest commits for the current branch |
| `git merge develop` | Brings `develop`'s changes into your current branch |
| `git add .` | Stages all changes for the next commit |
| `git commit -m "message"` | Saves staged changes as a commit |
| `git push` | Uploads your commits to GitHub |
| `git log --oneline -10` | Shows the last 10 commits |
| `git diff` | Shows unstaged changes line by line |
| `git restore <file>` | Discards your changes to a file (careful) |

### Terraform (run inside a layer folder)

| Command | What it does |
|---------|--------------|
| `terraform init -backend-config=../backend.hcl` | Downloads providers, connects to the S3 state |
| `terraform fmt -recursive` | Auto-formats the code |
| `terraform validate` | Checks the syntax |
| `terraform plan -out=session.tfplan` | Previews changes and saves the plan |
| `terraform apply session.tfplan` | Applies exactly the saved plan |
| `terraform output` | Shows outputs (IDs, ARNs) |
| `terraform destroy` | Deletes everything in this layer |
| `terraform state list` | Lists what Terraform is managing |

### AWS CLI

| Command | What it does |
|---------|--------------|
| `aws sso login` | Logs in again when your token expires |
| `aws sts get-caller-identity` | Shows who you're logged in as |
| `echo $AWS_PROFILE` | Should print `group3` |

---

## 8. Troubleshooting

| Error | Cause | Fix |
|-------|-------|-----|
| `ExpiredToken` / `Token has expired` | Your SSO session timed out | `aws sso login` |
| `Error acquiring the state lock` | Someone else is applying right now | Wait, and check Discord. Never force-unlock without asking. |
| `Unable to find remote state` | The persistent layer is missing or the bucket name is wrong | Check `state_bucket` in `terraform.tfvars` |
| `secret ... is scheduled for deletion` | A leftover from an interrupted destroy | `aws secretsmanager delete-secret --secret-id vaultwarden/database-url --force-delete-without-recovery` (same for `vaultwarden/admin-token`) |
| `DBSnapshotAlreadyExists` | The final snapshot name was reused | Run `terraform apply` again; it generates a new name |
| `rejected ... (fetch first)` on push | GitHub has commits you don't have | `git pull`, then `git push`. Never `--force`. |
| `not a git repository` | You're in the wrong folder | `cd /c/dev/UNO-Cloud-Group3` |
| `$env:...: command not found` | PowerShell syntax in Git Bash | Use `export AWS_PROFILE=group3` |
| A secret or `.tfstate` got committed | `.gitignore` missed it | Tell Augusto right away. The secret must be rotated, because Git history keeps it. |

Still stuck? Post the full error text and the command you ran in Discord.
