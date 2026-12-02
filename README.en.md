# HashiCorp Vault — Docker Compose Simulation (Single Node & Multi Node 3-Node HA)

🌐 **Language / Bahasa:** [🇮🇩 Bahasa Indonesia (Default)](./README.md) | **🇬🇧 English**  
🛠️ **CLI Cheatsheet & Troubleshooting:** [TROUBLESHOOTING-CHEATSHEET.en.md](./TROUBLESHOOTING-CHEATSHEET.en.md) | [Bahasa Indonesia](./TROUBLESHOOTING-CHEATSHEET.md)  
📚 **Official HashiCorp Vault Documentation:** [https://developer.hashicorp.com/vault](https://developer.hashicorp.com/vault)

This project provides a ready-to-use [**HashiCorp Vault**](https://developer.hashicorp.com/vault) simulation powered by Docker Compose, complete with `install.sh`, `install-docker.sh`, `start.sh`, and `stop.sh` bash scripts for one-line `curl` installation, automatic Docker & Docker Compose checking/installation, and switching between **Single Node (1 Node)** and **Multi Node High Availability (3-Node Raft Cluster + HAProxy Load Balancer)** architectures — pre-configured for **remote access from other hosts over the network (LAN/VPN/Remote)**.

---

## Table of Contents

1. [Versions & Components](#1-versions--components)
2. [Architecture & Directory Structure](#2-architecture--directory-structure)
3. [Installation & Usage (Install, Start & Stop)](#3-installation--usage-install-start--stop)
4. [Remote Access (Access from Other Hosts)](#4-remote-access-access-from-other-hosts)
5. [Accessing Vault: GUI (Web UI), CLI, and API](#5-accessing-vault-gui-web-ui-cli-and-api)
6. [Manual Initialization, Unseal & Failover Simulation](#6-manual-initialization-unseal--failover-simulation)
7. [What Is HashiCorp Vault & What Does It Do?](#7-what-is-hashicorp-vault--what-does-it-do)
8. [Database Secrets Management Use Cases & Supported Databases](#8-database-secrets-management-use-cases--supported-databases)
9. [Official References (HashiCorp Vault Documentation)](#9-official-references-hashicorp-vault-documentation)

---

## 1. Versions & Components

| Component | Image & Version | Description |
| :--- | :--- | :--- |
| **HashiCorp Vault** | `hashicorp/vault:2.2.2` | Latest stable release in the Vault 2.x line (Community Edition) with **Integrated Storage (Raft)** and **Web UI enabled**. |
| **HAProxy** | `haproxy:3.0-alpine` | Load balancer for Multi Node mode; automatically routes traffic to the **Active Leader** via the `/v1/sys/health` health check. |
| **Storage Backend** | Raft Integrated Storage | Built-in storage with no external Consul required; supports native HA replication and snapshot backups. |

> **Vault 2.x Configuration Notes:**
> - Starting with Vault 2.x, the official container no longer requires the `IPC_LOCK` kernel capability, so `disable_mlock = true` is explicitly configured across all HCL files (which is also the official recommendation for Raft Integrated Storage).
> - Image versions can be changed anytime via the `.env` file (`VAULT_VERSION` & `HAPROXY_VERSION`).

---

## 2. Architecture & Directory Structure

### Mode 1: Single Node (`docker-compose.single.yml`)
Ideal for local development, learning Vault, or quick feature testing.
- **1 Vault Container** (`vault-single`) with persistent Raft storage (`vault_single_data`).
- Listens on `0.0.0.0:8200` (API & Web UI).

### Mode 2: Multi Node HA — 3 Nodes (`docker-compose.multi.yml`)
Simulates a production High Availability (HA) architecture capable of tolerating **1 node failure out of 3** (Raft quorum = 2 nodes).
- **3 Vault Containers** (`vault-1`, `vault-2`, `vault-3`) joined into a single Raft cluster (`retry_join`).
  - 1 node acts as the **Active Leader** (handles read/write requests).
  - 2 nodes act as **Standby Followers** (ready to take over automatically if the Leader goes down).
- **1 HAProxy Container** (`vault-haproxy`) on port `8200` that forwards traffic exclusively to the Active Leader (HTTP `200` on `/v1/sys/health`), plus a monitoring stats dashboard on port `8404/stats`.

```text
                        [ Client / App / CLI / Browser (Remote Host) ]
                                             |
                                  http://<HOST_IP>:8200
                                             |
                                    +-----------------+
                                    |  HAProxy (:8200)|  <-- Stats UI: :8404/stats
                                    +-----------------+
                                      /      |      \
                     (Active: 200)   /  (Standby:429) \  (Standby: 429)
                                    v        v        v
                            +---------+  +---------+  +---------+
                            | vault-1 |==| vault-2 |==| vault-3 |  <-- Raft Cluster (:8201 internal)
                            | (:8201) |  | (:8202) |  | (:8203) |  <-- Direct UI/API port on host
                            +---------+  +---------+  +---------+
```

### Port Mapping

| Host Port | Mode | Purpose |
| :--- | :--- | :--- |
| **`8200`** | Single & Multi | Primary Vault API & Web UI endpoint (in Multi Node mode, routed through HAProxy to the Active Leader). |
| **`8201`** | Multi | Direct access to `vault-1` (for manual init/unseal or node inspection). |
| **`8202`** | Multi | Direct access to `vault-2`. |
| **`8203`** | Multi | Direct access to `vault-3`. |
| **`8404`** | Multi | HAProxy statistics dashboard (`http://<HOST_IP>:8404/stats`). |

### Directory Structure

```text
.
├── .env.example                     # Environment configuration template
├── .gitignore                       # Prevents .env & keys/ folder from being committed to git
├── docker-compose.single.yml        # Compose file for Vault Single Node
├── docker-compose.multi.yml         # Compose file for Vault Multi Node (3 Nodes + HAProxy)
├── install.sh                       # One-line Vault installer script (Single / Multi Node) via curl
├── install-docker.sh                # Universal Docker + Docker Compose checker & installer (all Linux OS)
├── start.sh                         # Bash script to start Vault (Single / Multi)
├── stop.sh                          # Bash script to stop / reset Vault
├── config/
│   ├── single/
│   │   └── vault.hcl                # Vault Single Node configuration
│   └── multi/
│       ├── vault-1.hcl              # Node 1 configuration (Raft + retry_join)
│       ├── vault-2.hcl              # Node 2 configuration (Raft + retry_join)
│       ├── vault-3.hcl              # Node 3 configuration (Raft + retry_join)
│       └── haproxy.cfg              # HAProxy Load Balancer configuration
├── keys/                            # (Auto-created on --auto-init) Stores unseal keys & root token
├── README.md                        # Indonesian Documentation (Default)
├── README.en.md                     # English Documentation (This file)
├── TROUBLESHOOTING-CHEATSHEET.md    # CLI Cheatsheet & Troubleshooting Guide (Indonesian)
└── TROUBLESHOOTING-CHEATSHEET.en.md # CLI Cheatsheet & Troubleshooting Guide (English)
```

---

## 3. Installation & Usage (Install, Start & Stop)

### Quick One-Line Install via `curl` from Repository (Single Node & Multi Node)

You can install and run Vault directly from the repository without manually running `git clone` by using `install.sh`. The script automatically downloads all configuration files & scripts to `./vault` (customizable via `--dir`), checks/installs **Docker & Docker Compose** if missing, and starts Vault with **auto-init & auto-unseal**.

#### Single Node (1 Node + Raft Storage)
```bash
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install.sh | bash -s -- single
```

#### Multi Node HA (3-Node Raft Cluster + HAProxy Load Balancer)
```bash
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install.sh | bash -s -- multi
```

#### Additional Options When Installing via `curl`
```bash
# Specify target installation directory & manual server IP (e.g., LAN/VPN/Public IP)
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install.sh | bash -s -- multi --dir /opt/vault --host-ip 192.168.1.50

# Run without auto-init (to practice manual init & unseal via Web UI/CLI)
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install.sh | bash -s -- single --no-init
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install.sh | bash -s -- multi --no-init

# Skip automatic Docker check/installation (if Docker is already installed)
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install.sh | bash -s -- single --skip-docker

# Download configuration files & scripts only without starting containers
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install.sh | bash -s -- --download-only --dir ./vault
```

### Prerequisites
- **Docker** and **Docker Compose v2+** (`docker compose version`) installed and running.
  - If not installed yet, use `install-docker.sh` (see guide below).
- *(Optional)* Copy `.env.example` to `.env` if you want to customize default ports, Vault version, or a static host IP:
  ```bash
  cp .env.example .env
  ```

### Check & Install Docker / Docker Compose (`./install-docker.sh`)

The `install-docker.sh` script automatically checks for `curl`, **Docker Engine**, **Docker Compose v2 plugin**, and the Docker daemon status. If missing, it installs `curl` (when needed) and installs Docker + Docker Compose from the **official repository** matching your Linux distribution (**Debian/Ubuntu/Mint/Pop!_OS/Kali/Raspbian, Fedora, RHEL/CentOS/Rocky/AlmaLinux/Oracle Linux, Amazon Linux 2/2023, openSUSE/SLES, Arch/Manjaro, Alpine Linux**, plus the official `get.docker.com` fallback for other distros).

#### A. Run Directly via `curl` from Repository (Without Cloning)
```bash
# Check and automatically install Docker + Docker Compose if missing
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install-docker.sh | bash

# Check installation status only without installing anything
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install-docker.sh | bash -s -- --check-only

# Install without adding the current user to the docker group
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install-docker.sh | bash -s -- --yes --skip-group
```

#### B. Run Locally (After Cloning the Repo)
```bash
# Check status and install interactively (asks for confirmation)
./install-docker.sh

# Check status of curl, Docker, Docker Compose, and daemon only
./install-docker.sh --check-only

# Check and install automatically without confirmation
./install-docker.sh --yes

# Show full list of options
./install-docker.sh --help
```

> **Note after a fresh installation:**
> The script automatically enables the Docker service and adds your user to the `docker` group. To run `docker` and `./start.sh` without `sudo` in your current terminal session right away, run:
> ```bash
> newgrp docker
> ```
> (or log out and log back in).

### Starting Vault (`./start.sh`)

#### A. Interactive Mode (Selection Menu)
Run without arguments to choose Single Node or Multi Node from an interactive menu:
```bash
./start.sh
```
The script will prompt you for:
1. Architecture mode: **1) Vault Single Node** or **2) Vault Multi Node (3-Node HA)**.
2. Whether to perform **auto-init & auto-unseal** automatically.

> If the other mode is currently running, `start.sh` automatically stops the previous mode first (without deleting data volumes) to avoid port `8200` conflicts.

#### B. Non-Interactive Mode (Direct CLI Arguments)
```bash
# Start Single Node and automatically init + unseal
./start.sh single --auto-init

# Start Multi Node (3-Node HA + HAProxy) and automatically init + Raft join + unseal all nodes
./start.sh multi --auto-init

# Specify the server IP manually (e.g., VPN / Public IP) for remote host access
./start.sh multi --host-ip 192.168.1.50 --auto-init

# Start without auto-init (to practice manual init & unseal via GUI/CLI)
./start.sh multi --no-init

# Show all help options
./start.sh --help
```

> **Notes on `--auto-init`:**
> - The script initializes Vault with the standard **5 key shares** and a **threshold of 3**, then saves the credentials to `keys/vault-single-keys.txt` or `keys/vault-multi-keys.txt` (`chmod 600`).
> - If containers were previously stopped (without `--clean`) and started again with `--auto-init`, the script detects that Vault is already initialized and automatically **unseals** it.
> - **Security Warning:** Storing unseal keys in a local plain-text file is **strictly for lab/simulation purposes**. In production, use Auto-Unseal (AWS KMS, GCP KMS, Azure Key Vault, Transit) or distribute Shamir key shares separately to individual key custodians.

### Stopping Vault (`./stop.sh`)

#### A. Interactive Mode
```bash
./stop.sh
```
Displays currently running containers, lets you pick which mode to stop (`Single`, `Multi`, or `All`), and asks whether you also want to remove data volumes & keys.

#### B. Non-Interactive Mode
```bash
# Stop Single Node (secrets & data volumes are preserved)
./stop.sh single

# Stop Multi Node (secrets & data volumes are preserved)
./stop.sh multi

# Stop all Vault containers
./stop.sh all

# Stop & FULL RESET (deletes Docker volumes + simulation key files)
./stop.sh single --clean
./stop.sh multi --clean
./stop.sh all --clean
```

---

## 4. Remote Access (Access from Other Hosts)

This simulation is designed to be accessible not only from `localhost`, but also from **other computers, servers, or applications on your network**:

1. **Listener & Port Binding on `0.0.0.0`:**
   All Vault listeners (`0.0.0.0:8200`) and Docker Compose port mappings (`0.0.0.0:8200:8200`) bind to all network interfaces on the host.
2. **Automatic `VAULT_API_ADDR` Configuration:**
   `start.sh` automatically detects your server's primary LAN IP and injects it into `VAULT_API_ADDR`. You can also set it explicitly:
   - Via CLI argument: `./start.sh multi --host-ip <YOUR_SERVER_IP> --auto-init`
   - Or via `.env`: `VAULT_HOST_IP=<YOUR_SERVER_IP>`
3. **Firewall Configuration on the Docker Host:**
   Make sure the required ports are allowed through the host firewall (if enabled):
   ```bash
   # Example for Ubuntu / Debian (UFW)
   sudo ufw allow 8200/tcp
   # Optional for direct node access & HAProxy Stats in Multi Node mode:
   sudo ufw allow 8201:8203/tcp
   sudo ufw allow 8404/tcp

   # Example for RHEL / Rocky / CentOS (firewalld)
   sudo firewall-cmd --permanent --add-port=8200/tcp
   sudo firewall-cmd --permanent --add-port=8201-8203/tcp
   sudo firewall-cmd --permanent --add-port=8404/tcp
   sudo firewall-cmd --reload
   ```
4. **Verify Connectivity from Another Host:**
   From another machine on the same network, run:
   ```bash
   curl http://<VAULT_SERVER_IP>:8200/v1/sys/health
   ```
   If reachable and unsealed, Vault returns a JSON payload with HTTP `200`.

> **Production Note (TLS/HTTPS):**
> This simulation uses plain HTTP (`tls_disable = true`) for hassle-free testing without SSL certificates. For staging/production environments accessed over a network, **always enable TLS** (either directly on Vault's [`listener "tcp"`](https://developer.hashicorp.com/vault/docs/configuration/listener/tcp) or via HTTPS termination on your Reverse Proxy/Load Balancer).

---

## 5. Accessing Vault: GUI (Web UI), CLI, and API

### A. Access via GUI (Web UI)

1. Open your browser (from the local host or a remote machine) and navigate to:
   - **Primary URL:** `http://<VAULT_SERVER_IP>:8200/ui`
   - *(Multi Node only)* **HAProxy Stats Dashboard:** `http://<VAULT_SERVER_IP>:8404/stats` (to see which node is `UP`/Active vs `DOWN`/Standby).
   - *(Multi Node only)* **Direct Per-Node Access:**
     - Node 1: `http://<VAULT_SERVER_IP>:8201/ui`
     - Node 2: `http://<VAULT_SERVER_IP>:8202/ui`
     - Node 3: `http://<VAULT_SERVER_IP>:8203/ui`
2. On the Vault UI login screen:
   - Select Method: **Token**
   - Enter the **Initial Root Token** printed during `./start.sh ... --auto-init` (or check `keys/vault-*-keys.txt`).
   - Click **Sign In**.
3. From the Web UI, you can:
   - Enable and manage **Secrets Engines** (KV, Database, PKI, Transit, etc.).
   - Configure **Access / Auth Methods** (Userpass, AppRole, OIDC, LDAP, Kubernetes).
   - Create **ACL Policies** (including using the **Visual Policy Generator** in Vault 2.x).
   - Monitor **Raft Storage Peers** (under the *Cluster / Raft Storage* menu).

---

### B. Access via CLI (Vault CLI)

#### Option 1: Using Vault CLI from a Remote Host
Install the HashiCorp Vault CLI on your client machine (Linux/macOS/Windows) following the [official HashiCorp Vault installation guide](https://developer.hashicorp.com/vault/install), then point `VAULT_ADDR` to your Vault server:

```bash
# 1. Set the Vault server address (replace with your Docker host IP)
export VAULT_ADDR='http://192.168.1.50:8200'

# 2. Check Vault status
vault status

# 3. Log in using the Root Token (or another user token)
vault login <ROOT_TOKEN>

# 4. Example: Enable KV Secrets Engine v2 and write/read a secret
vault secrets enable -path=secret kv-v2
vault kv put secret/app/prod api_key="secret-123" env="production"
vault kv get secret/app/prod

# 5. (Multi Node only) List Raft cluster peers
vault operator raft list-peers
```

#### Option 2: Using Vault CLI Inside the Container (No Host CLI Installation Needed)
```bash
# For Single Node:
docker exec -it vault-single vault status
docker exec -it -e VAULT_TOKEN=<ROOT_TOKEN> vault-single vault secrets list

# For Multi Node (example via vault-1):
docker exec -it vault-1 vault status
docker exec -it -e VAULT_TOKEN=<ROOT_TOKEN> vault-1 vault operator raft list-peers
```

---

### C. Access via HTTP REST API (`curl`)

Every Vault operation is exposed via the [official Vault HTTP REST API](https://developer.hashicorp.com/vault/api-docs) (ideal for CI/CD pipelines and application integrations):

```bash
# Check health status (no token required)
curl -s http://<VAULT_SERVER_IP>:8200/v1/sys/health | jq .

# Read a KV v2 secret via API
curl -s \
  --header "X-Vault-Token: <ROOT_TOKEN>" \
  http://<VAULT_SERVER_IP>:8200/v1/secret/data/app/prod | jq .
```

---

## 6. Manual Initialization, Unseal & Failover Simulation

### Manual Initialization & Unseal (When Using `--no-init`)

#### Single Node:
```bash
docker exec -it vault-single vault operator init
# Record the 5 Unseal Keys and Initial Root Token, then run 3 times with different keys:
docker exec -it vault-single vault operator unseal <KEY_1>
docker exec -it vault-single vault operator unseal <KEY_2>
docker exec -it vault-single vault operator unseal <KEY_3>
```

#### Multi Node (3 Nodes):
```bash
# 1. Initialize on vault-1 only
docker exec -it vault-1 vault operator init

# 2. Unseal vault-1 (3 different keys) so it becomes the Active Leader
docker exec -it vault-1 vault operator unseal <KEY_1>
docker exec -it vault-1 vault operator unseal <KEY_2>
docker exec -it vault-1 vault operator unseal <KEY_3>

# 3. Join & unseal vault-2 and vault-3 using the SAME unseal keys
for node in vault-2 vault-3; do
  docker exec -it "$node" vault operator raft join http://vault-1:8200
  docker exec -it "$node" vault operator unseal <KEY_1>
  docker exec -it "$node" vault operator unseal <KEY_2>
  docker exec -it "$node" vault operator unseal <KEY_3>
done
```

### High Availability & Automatic Failover Simulation (Multi Node Mode)

You can test the resilience of the 3-node cluster by stopping the Active Leader:

```bash
# 1. Check which node is currently the leader (usually vault-1)
docker exec -e VAULT_TOKEN=<ROOT_TOKEN> vault-1 vault operator raft list-peers

# 2. Force-stop the leader (vault-1)
docker stop vault-1

# 3. Wait a few seconds, then query the HAProxy endpoint (:8200) — STILL ACCESSIBLE!
curl -s http://<VAULT_SERVER_IP>:8200/v1/sys/health

# 4. Check the new leader via vault-2 (either vault-2 or vault-3 is automatically elected leader)
docker exec -e VAULT_TOKEN=<ROOT_TOKEN> vault-2 vault operator raft list-peers

# 5. Bring vault-1 back online and unseal it to rejoin as a follower
docker start vault-1
./start.sh multi --auto-init
```

---

## 7. What Is HashiCorp Vault & What Does It Do?

**HashiCorp Vault** is an **Identity-Based Secrets & Encryption Management** platform used to securely store, access, distribute, and protect sensitive data (such as database passwords, API keys, tokens, TLS certificates, and encryption keys) centrally across modern infrastructure.

### Problems Vault Solves
Without Vault, credentials often suffer from *secret sprawl* — scattered across `.env` files, Git source code, CI/CD configs, or shared over chat without audit trails or expiration.

### Core Capabilities of HashiCorp Vault

1. **Centralized Secrets Management (Static & Dynamic Secrets)**
   - **Static Secrets (KV v2):** Stores confidential key-value configurations with versioning, soft-delete, and encryption at rest (AES-256-GCM).
   - **Dynamic Secrets:** Generates unique credentials on demand (for databases, AWS/GCP/Azure cloud IAM, RabbitMQ, etc.) and automatically destroys them once their **TTL / Lease** expires.
2. **Identity-Based Authentication & Fine-Grained Authorization (ACL Policies)**
   - Supports multiple login methods for both humans and machines/applications: **AppRole**, **Kubernetes**, **AWS/GCP/Azure IAM**, **OIDC/SSO (Keycloak, Okta, Entra ID)**, **LDAP/AD**, **JWT**, and **Userpass**.
   - Enforces *least-privilege* access using HCL-based ACL Policies.
3. **Encryption as a Service (Transit Secrets Engine)**
   - Applications can encrypt and decrypt sensitive data (e.g., national IDs, credit cards, PII) through Vault's API without ever storing encryption keys inside the application or database, complete with automated key rotation.
4. **PKI & Certificate Management (PKI Secrets Engine)**
   - Acts as an Internal Certificate Authority (CA) that automatically issues short-lived TLS certificates for microservices, mTLS, and internal servers.
5. **Leasing, Renewal, & Instant Revocation**
   - Every dynamic secret and token carries a TTL. In the event of a breach or leak, administrators can revoke all affected credentials immediately with a single command.
6. **Audit Logging & Compliance**
   - Logs every request and response handled by Vault (requester identity, accessed path, timestamp, status) to satisfy security and compliance audits (ISO 27001, SOC 2, PCI-DSS, HIPAA).

---

## 8. Database Secrets Management Use Cases & Supported Databases

One of HashiCorp Vault's standout features is the **Database Secrets Engine**, which fundamentally transforms how applications and engineering teams authenticate to databases.

### A. 5 Key Database Secrets Management Use Cases

#### 1. Dynamic Database Credentials (Zero Static Passwords)
- **How It Works:** When an application starts up or needs a database connection, it authenticates to Vault (e.g., via AppRole or Kubernetes) and requests credentials for a specific role. Vault executes `CREATE USER ...` on the target database, creating a unique temporary account (e.g., `v-approle-readonly-a8f3k2`) with scoped permissions and a short TTL (e.g., `1h`).
- **Benefits:**
  - Every application instance gets its own unique username & password (making database audit log attribution effortless during anomaly investigations).
  - Once the TTL expires, Vault automatically removes the user (`DROP USER`) from the database — leaving zero "zombie" credentials behind.

#### 2. Static Roles & Automated Password Rotation (For Legacy Applications)
- **How It Works:** For legacy applications that can only use a single fixed database account (and cannot handle dynamically created usernames), Vault manages that account as a **Static Role** and rotates its password automatically on a schedule (e.g., every 24 hours or 7 days).
- **Benefits:** Passwords rotate regularly without manual DBA intervention, while applications simply fetch the latest password via Vault API or Vault Agent.

#### 3. Root Credential Rotation (Zero Human Knowledge)
- **How It Works:** Once Vault is configured with a database admin account to manage users, an administrator runs `vault write -f database/rotate-root/<db-name>`. Vault immediately replaces the admin password with a complex random password stored encrypted exclusively inside Vault.
- **Benefits:** No human (not even DBAs or DevOps engineers) knows the database root/admin password.

#### 4. Just-in-Time (JIT) Access for Developers & DBAs
- **How It Works:** A developer or DBA who needs to troubleshoot a production database logs in to Vault (via SSO/OIDC/LDAP) and requests a temporary 30-minute read-only credential through the CLI or Web UI.
- **Benefits:** Eliminates permanently shared production database passwords; access is automatically revoked once the task is complete.

#### 5. Incident Response & Instant Revocation (Kill-Switch)
- **How It Works:** If a microservice or developer laptop is suspected of being compromised, the security team simply runs `vault lease revoke -prefix database/creds/<role>` or revokes the specific lease ID.
- **Benefits:** Only the compromised credentials are revoked instantaneously — without disrupting other applications or causing downtime from mass password rotation.

---

### B. Supported Databases in HashiCorp Vault

Vault supports a wide range of SQL and NoSQL databases through official **Built-in Database Plugins** and ecosystem plugins:

| Category | Supported Databases | Key Feature Support |
| :--- | :--- | :--- |
| **Relational / SQL** | **PostgreSQL** *(including AWS RDS/Aurora, GCP Cloud SQL, CockroachDB)* | Dynamic Roles, Static Roles, Root Rotation |
| **Relational / SQL** | **MySQL & MariaDB** *(including AWS RDS/Aurora)* | Dynamic Roles, Static Roles, Root Rotation |
| **Relational / SQL** | **Microsoft SQL Server (MSSQL)** | Dynamic Roles, Static Roles, Root Rotation |
| **Relational / SQL** | **Oracle Database** | Dynamic Roles, Static Roles, Root Rotation |
| **Relational / SQL** | **SAP HANA (HanaDB)** | Dynamic Roles, Static Roles, Root Rotation |
| **Data Warehouse** | **Snowflake** | Dynamic Roles, Static Roles, Root Rotation |
| **Data Warehouse** | **Amazon Redshift** | Dynamic Roles, Static Roles, Root Rotation |
| **NoSQL / Document** | **MongoDB** & **MongoDB Atlas** | Dynamic Roles, Static Roles, Root Rotation |
| **NoSQL / Document** | **Couchbase** | Dynamic Roles, Static Roles, Root Rotation |
| **In-Memory / Cache** | **Redis** & **Redis Enterprise** *(ACL-based)* | Dynamic Roles, Static Roles, Root Rotation |
| **Wide-Column** | **Apache Cassandra** | Dynamic Roles, Static Roles, Root Rotation |
| **Search / Analytics** | **Elasticsearch / OpenSearch** | Dynamic Roles, Static Roles, Root Rotation |
| **Time-Series** | **InfluxDB** | Dynamic Roles, Static Roles, Root Rotation |
| **Cloud Managed DB** | **AWS DynamoDB / RDS IAM**, **GCP Cloud SQL / Spanner**, **Azure SQL** | Dynamic Credentials via Database Engine or Cloud Secrets Engine |
| **Custom Database** | **Custom Database Plugin (Go gRPC)** | Extensible for proprietary/internal databases |

---

### C. Quick Example: Dynamic Database Secret Setup (PostgreSQL)

Below is an overview of configuring Vault's Database Secrets Engine for PostgreSQL:

```bash
# 1. Enable the Database Secrets Engine
vault secrets enable database

# 2. Register the PostgreSQL connection in Vault
vault write database/config/my-postgres \
    plugin_name=postgresql-database-plugin \
    allowed_roles="app-readonly" \
    connection_url="postgresql://{{username}}:{{password}}@<DB_HOST>:5432/mydb?sslmode=disable" \
    username="vault_admin" \
    password="initial_admin_password"

# 3. (Recommended) Rotate the root password so only Vault knows it
vault write -f database/rotate-root/my-postgres

# 4. Create a Dynamic Role (provisions temporary read-only users with 1h TTL, max 24h)
vault write database/roles/app-readonly \
    db_name=my-postgres \
    creation_statements="CREATE ROLE \"{{name}}\" WITH LOGIN PASSWORD '{{password}}' VALID UNTIL '{{expiration}}'; \
        GRANT SELECT ON ALL TABLES IN SCHEMA public TO \"{{name}}\";" \
    revocation_statements="REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA public FROM \"{{name}}\"; \
        DROP ROLE IF EXISTS \"{{name}}\";" \
    default_ttl="1h" \
    max_ttl="24h"

# 5. Applications or users request dynamic credentials (every call generates a brand-new user & password!)
vault read database/creds/app-readonly
```

Sample output:
```text
Key                Value
---                -----
lease_id           database/creds/app-readonly/f3a9c1...
lease_duration     1h
lease_renewable    true
password           A1b2C3d4-E5f6-G7h8
username           v-token-app-read-k9x2m1-1796102500
```

After `1h` elapses (or whenever the lease is revoked), Vault automatically executes `revocation_statements` and drops the user from PostgreSQL.

---

## 9. Official References (HashiCorp Vault Documentation)

All concepts, configurations, CLI commands, and APIs in this simulation reference the official **HashiCorp Developer — Vault** documentation portal:

| Topic | Official URL |
| :--- | :--- |
| **HashiCorp Vault Main Portal** | https://developer.hashicorp.com/vault |
| **Official Vault Documentation** | https://developer.hashicorp.com/vault/docs |
| **Official Vault Installation (CLI & Server)** | https://developer.hashicorp.com/vault/install |
| **Official HashiCorp Vault Tutorials** | https://developer.hashicorp.com/vault/tutorials |
| **HTTP API Reference** | https://developer.hashicorp.com/vault/api-docs |
| **Health Check API (`/v1/sys/health`)** | https://developer.hashicorp.com/vault/api-docs/system/health |
| **Vault CLI Commands Reference** | https://developer.hashicorp.com/vault/docs/commands |
| **Integrated Storage (Raft)** | https://developer.hashicorp.com/vault/docs/configuration/storage/raft |
| **High Availability (HA) Concepts** | https://developer.hashicorp.com/vault/docs/concepts/ha |
| **Seal / Unseal & Auto-Unseal** | https://developer.hashicorp.com/vault/docs/concepts/seal |
| **TCP Listener & TLS Configuration** | https://developer.hashicorp.com/vault/docs/configuration/listener/tcp |
| **Secrets Engines Overview** | https://developer.hashicorp.com/vault/docs/secrets |
| **KV Secrets Engine (Version 2)** | https://developer.hashicorp.com/vault/docs/secrets/kv/kv-v2 |
| **Database Secrets Engine** | https://developer.hashicorp.com/vault/docs/secrets/databases |
| **PostgreSQL Database Secrets Engine** | https://developer.hashicorp.com/vault/docs/secrets/databases/postgresql |
| **Transit Secrets Engine (Encryption as a Service)** | https://developer.hashicorp.com/vault/docs/secrets/transit |
| **PKI Secrets Engine (Internal CA / TLS)** | https://developer.hashicorp.com/vault/docs/secrets/pki |
| **Auth Methods** | https://developer.hashicorp.com/vault/docs/auth |
| **ACL Policies** | https://developer.hashicorp.com/vault/docs/concepts/policies |
| **Audit Devices & Logging** | https://developer.hashicorp.com/vault/docs/audit |
