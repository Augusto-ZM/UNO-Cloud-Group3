# Vaultwarden on AWS: A Secured, Self-Hosted Password Manager

CSCI 4650 Introduction to Cloud Computing · Fall 2026 · Group 3

We deploy **Vaultwarden**, an open-source server compatible with the official Bitwarden apps, on AWS, and secure it with defense-in-depth controls. The whole environment is built from Terraform in about 20 minutes and torn down after each session to keep costs low.

Our work is the **cloud architecture and security** around the application: networking, identity, secrets, encryption, deployment, and operations.

- **Live URL (when deployed):** `https://vault.unocloudgroup3.com`
- **Region:** `us-east-1` (N. Virginia)
- **Deployment walkthrough:** [`infra/README.md`](infra/README.md)

---

## Team

| Member | Role |
|--------|------|
| Aleksey Vorobyev | Application deployment: Vaultwarden container, ECS Fargate, EFS, load balancer |
| Kyle Stubblefield | Documentation and testing: repository, README, threat model, functional testing |
| Augusto Zorrilla-Mendez | Security and infrastructure: VPC, IAM, Secrets Manager, Terraform |

---

## Architecture

```mermaid
flowchart TB
    user["Users: Bitwarden web vault,<br/>browser extension, mobile app"]
    dns["Route 53<br/>vault.unocloudgroup3.com"]
    acm["ACM certificate"]

    subgraph vpc["VPC 10.40.0.0/16 · 2 Availability Zones"]
        subgraph pub["Public subnets"]
            alb["Application Load Balancer<br/>HTTPS only, TLS 1.2+/1.3"]
            nat["NAT gateway<br/>outbound only"]
        end
        subgraph priv["Private subnets (no public IPs)"]
            ecs["Vaultwarden container<br/>ECS Fargate, port 8080"]
            efs["EFS<br/>signing key, attachments"]
        end
        subgraph iso["Isolated subnets (no internet route)"]
            rds["RDS PostgreSQL 16<br/>encrypted, TLS required"]
        end
    end

    sm["Secrets Manager<br/>DATABASE_URL, ADMIN_TOKEN"]
    cw["CloudWatch Logs"]

    user -->|"1. HTTPS 443"| alb
    dns -.->|alias| alb
    acm -.->|TLS cert| alb
    alb -->|"2. HTTP 8080"| ecs
    ecs -->|"3. NFS 2049, TLS"| efs
    ecs -->|"4. PostgreSQL 5432, TLS"| rds
    sm -.->|injected at start| ecs
    ecs -.->|logs| cw
    ecs -.->|image pull, AWS APIs| nat
```

Every arrow is allowed by exactly one security group rule. All other traffic is blocked.

---

## AWS services

| Service | Role in the project |
|---------|---------------------|
| **Amazon VPC** | Three-tier network across 2 AZs: public, private, and isolated subnets |
| **Amazon ECS on Fargate** | Runs the Vaultwarden container without managing servers |
| **Amazon RDS for PostgreSQL** | Stores user accounts and encrypted vault items, with automated backups |
| **Amazon EFS** | Persistent storage for the container's `/data` directory |
| **Elastic Load Balancing (ALB)** | Single public entry point; terminates HTTPS and redirects HTTP to HTTPS |
| **AWS Certificate Manager** | Free TLS certificate for the domain, renewed automatically |
| **Amazon Route 53** | Domain registration and DNS for `vault.unocloudgroup3.com` |
| **AWS Secrets Manager** | Database connection string and admin token, never stored in code |
| **AWS IAM** | Least-privilege task roles capped by a permissions boundary |
| **IAM Identity Center** | Team sign-in with MFA and temporary credentials; no access keys |
| **Amazon CloudWatch Logs** | Container and database logs |
| **Amazon S3** | Terraform state: versioned, encrypted, TLS-only, with state locking |

---

## Security highlights

- **No long-lived access keys.** Every person signs in through IAM Identity Center with MFA on every login. The CLI and Terraform use short-lived credentials.
- **Three-tier network.** Only the load balancer is public. The container has no public IP. The database has no route to the internet at all.
- **Least-privilege network rules.** Security groups reference each other instead of IP ranges, one rule per allowed connection. The default security group is stripped of all rules.
- **Encryption everywhere.** HTTPS at the load balancer, TLS to RDS (`rds.force_ssl = 1`) and to EFS, encryption at rest on RDS, EFS, and the state bucket. Vault items are also encrypted on the user's device before they leave it.
- **Secrets never in code.** Terraform generates the database password and admin token, stores them in Secrets Manager, and ECS injects them at startup.
- **Permissions boundary.** Every `vaultwarden-*` IAM role is capped by a boundary, so even an over-permissive policy edit cannot escalate privileges. Trust policies use `aws:SourceAccount` to prevent confused-deputy attacks.
- **Locked-down app.** Public signups are disabled; new users join only by admin invitation. The container runs as a non-root user.
- **Infrastructure as code, scanned.** All infrastructure is Terraform, scanned with Checkov. Every skipped check has a written reason in the code.
- **Cost control by design.** Hourly resources are destroyed after each session. The database writes a final snapshot on destroy and restores from it on the next apply, so no vault data is lost.

---

## Repository layout

```
.
├── README.md              This file
├── TEAM_GUIDE.md          Git workflow and Terraform session routine for the team
└── infra/
    ├── README.md          Step-by-step deployment walkthrough
    ├── backend.hcl.example
    ├── bootstrap/         S3 bucket for Terraform state (run once)
    ├── persistent/        TLS certificate for the domain (stays up)
    └── ephemeral/         Network, database, secrets, IAM, ECS, EFS, ALB (apply per session)
```

---

## Quick start

Full instructions are in [`infra/README.md`](infra/README.md). In short:

```bash
cd infra/bootstrap  && terraform init && terraform apply
cd ../persistent    && terraform init -backend-config=../backend.hcl && terraform apply
cd ../ephemeral     && terraform init -backend-config=../backend.hcl && terraform apply
```

Then open the `app_url` output, sign in to `/admin` with the token from Secrets Manager, invite a user, and create the account.

**Running cost:** about $0.11 per hour while the ephemeral layer is up; about $0.50 per month when it is down.
