# HashiCorp Vault — Command-Line Cheatsheet & Troubleshooting Guide

🌐 **Language / Bahasa:** [🇮🇩 Bahasa Indonesia (Default)](./TROUBLESHOOTING-CHEATSHEET.md) | **🇬🇧 English**  
📖 **Main Documentation:** [README.en.md](./README.en.md) | [README.md](./README.md)  
📚 **Official References:** [Vault CLI Docs](https://developer.hashicorp.com/vault/docs/commands) | [Vault HTTP API](https://developer.hashicorp.com/vault/api-docs)

This guide provides a **command-line cheatsheet (Vault CLI, REST API, Docker Compose)** and a **troubleshooting reference** for operating **HashiCorp Vault** (both Single Node and Multi Node 3-Node Raft HA + HAProxy).

---

## Table of Contents

### Part 1 — Vault Command-Line Cheatsheet
1. [Environment Variables & Running the CLI](#1-environment-variables--running-the-cli)
2. [Status, Health Checks & Exit Codes](#2-status-health-checks--exit-codes)
3. [Initialization, Seal/Unseal, Rekey & Root Token](#3-initialization-sealunseal-rekey--root-token)
4. [Raft Integrated Storage, HA Cluster & Snapshot Backup/Restore](#4-raft-integrated-storage-ha-cluster--snapshot-backuprestore)
5. [Auth Methods & Token Management](#5-auth-methods--token-management)
6. [ACL Policies (Access Control)](#6-acl-policies-access-control)
7. [Secrets Engines & KV v2](#7-secrets-engines--kv-v2)
8. [Dynamic Secrets, Leases, Database, Transit & PKI](#8-dynamic-secrets-leases-database-transit--pki)
9. [Audit Logging, Monitoring & Diagnostics](#9-audit-logging-monitoring--diagnostics)
10. [HTTP REST API (`curl`) Quick Reference](#10-http-rest-api-curl-quick-reference)
11. [Docker Compose & Repository Script Operations](#11-docker-compose--repository-script-operations)

### Part 2 — Vault Troubleshooting Guide
12. [Quick Triage Checklist (First 5 Minutes)](#12-quick-triage-checklist-first-5-minutes)
13. [Connection, HTTP/HTTPS, Firewall & Port Errors](#13-connection-httphttps-firewall--port-errors)
14. [Seal, Unseal & Initialization Issues](#14-seal-unseal--initialization-issues)
15. [Multi Node HA, Raft Cluster & Lost Quorum Issues](#15-multi-node-ha-raft-cluster--lost-quorum-issues)
16. [HAProxy Load Balancer Issues](#16-haproxy-load-balancer-issues)
17. [`403 permission denied`, Token & Policy Issues](#17-403-permission-denied-token--policy-issues)
18. [Storage, Volume Permissions, `mlock` & Disk Full Issues](#18-storage-volume-permissions-mlock--disk-full-issues)
19. [Dynamic Secrets & Lease Explosion Issues](#19-dynamic-secrets--lease-explosion-issues)
20. [Audit Device Issues (Vault Blocking All Requests)](#20-audit-device-issues-vault-blocking-all-requests)
21. [Quick Reference Table of Vault HTTP Status Codes](#21-quick-reference-table-of-vault-http-status-codes)

---

# Part 1 — Vault Command-Line Cheatsheet

## 1. Environment Variables & Running the CLI

### Key Environment Variables

| Variable | Example Value | Purpose |
| :--- | :--- | :--- |
| `VAULT_ADDR` | `http://127.0.0.1:8200` | Vault server address (CLI defaults to `https://127.0.0.1:8200`). |
| `VAULT_TOKEN` | `hvs.xxxxxxxxxxxx` | Authentication token (overrides `~/.vault-token`). |
| `VAULT_FORMAT` | `json` / `yaml` / `table` | CLI output format (very useful when piping into `jq`). |
| `VAULT_CACERT` | `/path/to/ca.crt` | Path to the CA certificate for TLS verification (production). |
| `VAULT_SKIP_VERIFY` | `true` | Skip TLS verification (dev/lab only — **never use in production**). |
| `VAULT_NAMESPACE` | `admin/team-a` | Target namespace (Vault Enterprise only). |
| `VAULT_CLIENT_TIMEOUT` | `60s` | Timeout for CLI requests to the Vault server. |

```bash
# Configure shell session (adjust to your Vault server IP)
export VAULT_ADDR='http://127.0.0.1:8200'
export VAULT_TOKEN='<ROOT_OR_USER_TOKEN>'

# JSON output example for scripting
vault status -format=json | jq .
```

### Running the CLI Inside a Docker Container (Without Installing Vault CLI on the Host)

```bash
# Single Node
docker exec -it vault-single vault status
docker exec -it -e VAULT_TOKEN=<TOKEN> vault-single vault secrets list

# Multi Node (run against any node: vault-1, vault-2, or vault-3)
docker exec -it vault-1 vault status
docker exec -it -e VAULT_TOKEN=<TOKEN> vault-1 vault operator raft list-peers

# Tip: define a temporary shell alias on the host for shorter commands
alias dvault='docker exec -it -e VAULT_TOKEN="$VAULT_TOKEN" vault-1 vault'
```

---

## 2. Status, Health Checks & Exit Codes

```bash
# Check server status (Initialized, Sealed, HA Mode, Active Node, Cluster ID)
vault status

# Check CLI & Server version
vault version

# Check host & system info (requires authentication)
vault read sys/host-info

# Health check via HTTP API (no token required)
curl -i -s http://127.0.0.1:8200/v1/sys/health
```

### `vault status` Exit Codes
| Exit Code | Meaning |
| :---: | :--- |
| **`0`** | Vault is **Unsealed** and ready. |
| **`1`** | An **Error** occurred (connection failed, timeout, TLS error, etc.). |
| **`2`** | Vault is **Sealed** (or not yet initialized). |

---

## 3. Initialization, Seal/Unseal, Rekey & Root Token

### Initialization & Seal / Unseal
```bash
# Default init (5 key shares, threshold 3)
vault operator init

# Custom init (e.g., 3 key shares, threshold 2) & save JSON output
vault operator init -key-shares=3 -key-threshold=2 -format=json > init-keys.json

# Unseal (repeat with different keys until the threshold is met)
vault operator unseal <UNSEAL_KEY_1>
vault operator unseal <UNSEAL_KEY_2>
vault operator unseal <UNSEAL_KEY_3>

# Reset unseal progress if a wrong key was entered
vault operator unseal -reset

# Manually seal Vault (security emergency — immediately locks all secrets)
vault operator seal

# Force the Active Leader to step down so a standby node takes over (HA)
vault operator step-down
```

### Rekey (Rotate Unseal Keys with Zero Downtime)
```bash
# 1. Start rekeying (e.g., change to 5 shares, threshold 3)
vault operator rekey -init -key-shares=5 -key-threshold=3

# 2. Check rekey status & nonce
vault operator rekey -status

# 3. Provide the OLD unseal keys until the threshold is met
vault operator rekey -nonce=<NONCE> <OLD_UNSEAL_KEY_1>
vault operator rekey -nonce=<NONCE> <OLD_UNSEAL_KEY_2>
vault operator rekey -nonce=<NONCE> <OLD_UNSEAL_KEY_3>

# Cancel rekeying if needed
vault operator rekey -cancel
```

### Generate a New Root Token (If the Root Token Was Lost or Revoked)
```bash
# 1. Initiate generate-root (record the OTP and Nonce returned!)
vault operator generate-root -init

# 2. Submit unseal keys until the threshold is met (final output contains Encoded Token)
vault operator generate-root -nonce=<NONCE> <UNSEAL_KEY_1>
vault operator generate-root -nonce=<NONCE> <UNSEAL_KEY_2>
vault operator generate-root -nonce=<NONCE> <UNSEAL_KEY_3>

# 3. Decode the actual Root Token using the OTP from step 1
vault operator generate-root -decode=<ENCODED_TOKEN> -otp=<OTP>

# Cancel if needed
vault operator generate-root -cancel
```

---

## 4. Raft Integrated Storage, HA Cluster & Snapshot Backup/Restore

### Raft Peers & Autopilot Management
```bash
# List Raft cluster peers, leader/follower roles, and voter status
vault operator raft list-peers

# Join a new/standby node to an active leader
vault operator raft join http://vault-1:8200

# Permanently remove a dead/decommissioned node from the Raft cluster
vault operator raft remove-peer <NODE_ID>
# Example:
vault operator raft remove-peer vault-3

# Inspect Raft Autopilot health (dead server cleanup, min quorum, server health)
vault operator raft autopilot state
vault operator raft autopilot get-config
```

### Raft Snapshot Backup & Restore (Essential for Production)
```bash
# === BACKUP ===
# Save a Raft snapshot from the Active Leader
vault operator raft snapshot save backup-$(date +%F-%H%M).snap

# When running via Docker (copy snapshot to host):
docker exec -e VAULT_TOKEN=<TOKEN> vault-1 \
  vault operator raft snapshot save /tmp/vault.snap
docker cp vault-1:/tmp/vault.snap ./vault-backup-$(date +%F).snap

# === RESTORE ===
# Restore a snapshot to the cluster (restores all secrets, policies, auth, tokens)
vault operator raft snapshot restore ./vault-backup.snap

# Force restore (use when restoring into a new cluster / different unseal keys)
vault operator raft snapshot restore -force ./vault-backup.snap

# When running via Docker:
docker cp ./vault-backup.snap vault-1:/tmp/vault-restore.snap
docker exec -e VAULT_TOKEN=<TOKEN> vault-1 \
  vault operator raft snapshot restore -force /tmp/vault-restore.snap
```

> **Important:** After running `snapshot restore -force` with different unseal keys, all nodes will switch to the unseal keys from the source snapshot.

---

## 5. Auth Methods & Token Management

### Auth Method Management
```bash
# List all enabled auth methods
vault auth list

# Enable auth methods
vault auth enable userpass
vault auth enable approle
vault auth enable kubernetes
vault auth enable oidc

# Disable an auth method (automatically revokes all tokens issued by that method!)
vault auth disable userpass
```

### Logging In with Different Methods
```bash
# Login using a Token
vault login <TOKEN>

# Login using Userpass
vault login -method=userpass username=admin

# AppRole setup & login example (for applications / CI-CD)
vault write auth/approle/role/my-app \
  token_policies="app-read" \
  token_ttl="1h" \
  token_max_ttl="4h"

vault read auth/approle/role/my-app/role-id
vault write -f auth/approle/role/my-app/secret-id

vault write auth/approle/login \
  role_id="<ROLE_ID>" \
  secret_id="<SECRET_ID>"
```

### Token Management
```bash
# Inspect the current token (policies, TTL, renewable, entity_id)
vault token lookup

# Inspect another token
vault token lookup <TARGET_TOKEN>

# Check capabilities of the current token on a specific path
vault token capabilities secret/data/app/prod

# Check capabilities of another token on a specific path
vault token capabilities <TARGET_TOKEN> secret/data/app/prod

# Create a new token with specific policy & TTL
vault token create -policy=app-read -ttl=2h -display-name="ci-deploy"

# Create an orphan token (will not be revoked when the parent token expires)
vault token create -orphan -policy=app-read -ttl=24h

# Renew token TTL
vault token renew
vault token renew -increment=1h <TARGET_TOKEN>

# Revoke a token (and its child tokens)
vault token revoke <TARGET_TOKEN>
vault token revoke -self
```

---

## 6. ACL Policies (Access Control)

```bash
# List all policies
vault policy list

# Read a policy
vault policy read app-read

# Create or update a policy from an HCL file
vault policy write app-read ./app-read.hcl

# Create a policy directly via stdin (heredoc)
vault policy write app-read - <<EOF
# Read secrets in KV v2 (MUST include /data/ prefix)
path "secret/data/app/*" {
  capabilities = ["read"]
}

# List secrets in UI/CLI (MUST include /metadata/ prefix)
path "secret/metadata/app/*" {
  capabilities = ["list", "read"]
}
EOF

# Format an HCL policy file
vault policy fmt ./app-read.hcl

# Delete a policy
vault policy delete app-read
```

### Policy Capabilities Summary
| Capability | Meaning |
| :--- | :--- |
| `create` | Create new data at the path (`POST`/`PUT`). |
| `read` | Read data at the path (`GET`). |
| `update` | Modify existing data (`POST`/`PUT`). |
| `patch` | Partial update (e.g., `vault kv patch`). |
| `delete` | Delete data (`DELETE`). |
| `list` | List keys/folders (`LIST`). |
| `sudo` | Access root-protected `sys/*` endpoints. |
| `deny` | Explicitly deny access (always overrides any other rule). |

---

## 7. Secrets Engines & KV v2

### Secrets Engine Management
```bash
# List all enabled secrets engines with paths & versions
vault secrets list -detailed

# Enable secrets engines
vault secrets enable -path=secret kv-v2
vault secrets enable database
vault secrets enable transit
vault secrets enable pki

# Tune default/max lease TTL for a secrets engine
vault secrets tune -default-lease-ttl=1h -max-lease-ttl=24h database/

# Disable an engine (DELETES all data & leases under that mount!)
vault secrets disable secret/
```

### KV Secrets Engine v2 Operations
```bash
# Write / overwrite all key-value pairs (creates a new version)
vault kv put secret/app/prod db_user="app" db_pass="s3cr3t" port="5432"

# Write from a JSON file
vault kv put secret/app/prod @secrets.json

# Partially update specific fields without overwriting others (KV v2)
vault kv patch secret/app/prod db_pass="new-s3cr3t"

# Read secret (latest version)
vault kv get secret/app/prod

# Extract a single field (great for bash/CI-CD variables)
vault kv get -field=db_pass secret/app/prod

# Read a specific version
vault kv get -version=1 secret/app/prod

# List secrets under a folder
vault kv list secret/app/

# Inspect metadata & version history
vault kv metadata get secret/app/prod

# Soft-delete the latest version (recoverable)
vault kv delete secret/app/prod

# Soft-delete specific versions
vault kv delete -versions=2 secret/app/prod

# Restore soft-deleted versions
vault kv undelete -versions=2 secret/app/prod

# Roll back to a previous version (creates a new version with the old content)
vault kv rollback -version=1 secret/app/prod

# PERMANENTLY destroy specific versions (irreversible!)
vault kv destroy -versions=1,2 secret/app/prod

# PERMANENTLY delete all versions and metadata of a secret
vault kv metadata delete secret/app/prod
```

> **Key Difference Between KV v1 and KV v2 Paths:**
> - **KV v1:** `vault read secret/app` -> API `/v1/secret/app`
> - **KV v2:** `vault kv get secret/app` -> API `/v1/secret/data/app` (metadata at `/v1/secret/metadata/app`)

---

## 8. Dynamic Secrets, Leases, Database, Transit & PKI

### Lease Management
```bash
# List active lease prefixes
vault list sys/leases/lookup/database/creds/app-readonly

# Inspect a single lease
vault lease lookup <LEASE_ID>

# Extend a lease TTL
vault lease renew -increment=1h <LEASE_ID>

# Revoke a single lease (immediately deletes credentials on target, e.g., DB user)
vault lease revoke <LEASE_ID>

# Revoke ALL leases under a prefix (emergency revocation!)
vault lease revoke -prefix database/creds/app-readonly

# Force-revoke leases inside Vault even if the target DB is unreachable
vault lease revoke -prefix -force database/creds/app-readonly
```

### Database Secrets Engine (Quick Reference)
```bash
# Request new dynamic credentials
vault read database/creds/app-readonly

# Rotate the root/admin database password managed by Vault
vault write -f database/rotate-root/my-postgres

# Reset database plugin connection if it dropped
vault write -f database/reset/my-postgres
```

### Transit Secrets Engine (Encryption as a Service)
```bash
vault secrets enable transit
# Create an encryption key
vault write -f transit/keys/app-key

# Encrypt data (plaintext must be base64-encoded)
vault write transit/encrypt/app-key plaintext=$(echo -n "sensitive-pii-123" | base64)

# Decrypt data
vault write transit/decrypt/app-key ciphertext="vault:v1:..."

# Rotate the encryption key to a new version
vault write -f transit/keys/app-key/rotate
```

### PKI Secrets Engine (Internal CA)
```bash
# Issue a TLS certificate from a PKI role
vault write pki_int/issue/internal-dot-local \
  common_name="api.internal.local" \
  ttl="72h"
```

---

## 9. Audit Logging, Monitoring & Diagnostics

```bash
# List active audit devices
vault audit list

# Enable file audit logging (ensure path is writable by user vault UID 100)
vault audit enable file file_path=/vault/logs/audit.log

# Enable audit logging to stdout (ideal for Docker logging drivers)
vault audit enable file file_path=stdout

# Disable an audit device
vault audit disable file/

# Live-stream server logs directly from the Vault CLI (great for debugging!)
vault monitor -log-level=debug

# Capture a full diagnostic bundle (metrics, pprof, host-info, server-status, logs)
vault debug -duration=30s -interval=10s -output=./vault-debug.tar.gz

# Read Prometheus / JSON metrics
vault read sys/metrics?format=prometheus
```

---

## 10. HTTP REST API (`curl`) Quick Reference

Every Vault CLI operation can be executed directly over the HTTP REST API with `curl`:

```bash
export VAULT_ADDR="http://127.0.0.1:8200"

# 1. Health Check (no token required)
curl -s "$VAULT_ADDR/v1/sys/health" | jq .

# 2. Unseal via API
curl -s --request PUT \
  --data '{"key": "<UNSEAL_KEY>"}' \
  "$VAULT_ADDR/v1/sys/unseal" | jq .

# 3. Write KV v2 Secret (note the {"data": {...}} wrapper and /data/ path)
curl -s \
  --header "X-Vault-Token: $VAULT_TOKEN" \
  --request POST \
  --data '{"data": {"username": "admin", "password": "secret"}}' \
  "$VAULT_ADDR/v1/secret/data/app/prod" | jq .

# 4. Read KV v2 Secret
curl -s \
  --header "X-Vault-Token: $VAULT_TOKEN" \
  "$VAULT_ADDR/v1/secret/data/app/prod" | jq '.data.data'

# 5. Login via AppRole
curl -s --request POST \
  --data '{"role_id":"<ROLE_ID>","secret_id":"<SECRET_ID>"}' \
  "$VAULT_ADDR/v1/auth/approle/login" | jq -r '.auth.client_token'

# 6. List Raft Peers via API
curl -s \
  --header "X-Vault-Token: $VAULT_TOKEN" \
  "$VAULT_ADDR/v1/sys/storage/raft/configuration" | jq .
```

---

## 11. Docker Compose & Repository Script Operations

Specific to this repository's Docker Compose simulation environment:

```bash
# Start Single Node / Multi Node (with auto-init & auto-unseal)
./start.sh single --auto-init
./start.sh multi --auto-init
./start.sh multi --host-ip 192.168.1.50 --auto-init

# Stop containers without deleting Raft data volumes
./stop.sh single
./stop.sh multi

# FULL reset (remove containers, Raft volumes, and keys/ files)
./stop.sh all --clean

# Check status of all Vault & HAProxy containers
docker ps -a --filter "name=vault"

# Stream container logs
docker logs -f vault-single
docker logs -f --tail=100 vault-1
docker logs -f --tail=100 vault-haproxy

# View unseal keys & root token generated by --auto-init (local simulation)
cat keys/vault-single-keys.txt
cat keys/vault-multi-keys.txt
```

---

# Part 2 — Vault Troubleshooting Guide

## 12. Quick Triage Checklist (First 5 Minutes)

When Vault has an issue, run this diagnostic sequence first to quickly isolate the root cause (Container vs Network vs Seal vs Quorum vs HAProxy vs Policy):

```bash
# 1. Verify containers are running and not crash-looping
docker ps -a --filter "name=vault"

# 2. Check health of every endpoint (Single: 8200 | Multi: 8200 HAProxy, 8201-8203 direct nodes)
for port in 8200 8201 8202 8203; do
  echo "=== Port $port ==="
  curl -s -w "\nHTTP_CODE: %{http_code}\n" "http://127.0.0.1:${port}/v1/sys/health"
done

# 3. Check Vault status directly inside each container
docker exec vault-1 vault status 2>&1 || true
docker exec vault-2 vault status 2>&1 || true
docker exec vault-3 vault status 2>&1 || true

# 4. Inspect recent errors in Vault & HAProxy logs
docker logs --tail=50 vault-1 2>&1 | grep -iE "error|warn|seal|raft|quorum|leader"
docker logs --tail=30 vault-haproxy

# 5. Inspect Raft cluster peers (replace with a valid token)
docker exec -e VAULT_TOKEN=<TOKEN> vault-1 vault operator raft list-peers
```

---

## 13. Connection, HTTP/HTTPS, Firewall & Port Errors

### A. `http: server gave HTTP response to HTTPS client`
- **Symptom:**
  ```text
  Error checking seal status: Get "https://127.0.0.1:8200/v1/sys/seal-status": http: server gave HTTP response to HTTPS client
  ```
- **Cause:** By default, the Vault CLI connects over **HTTPS**, while this simulation server runs with `tls_disable = true` (HTTP).
- **Solution:**
  ```bash
  export VAULT_ADDR='http://127.0.0.1:8200'
  vault status
  ```

### B. `x509: certificate signed by unknown authority` (TLS/Production Environments)
- **Cause:** The client does not trust the Vault server's CA certificate (self-signed or internal CA).
- **Solution:**
  ```bash
  # Proper production fix: point to your CA certificate file
  export VAULT_CACERT=/etc/ssl/certs/vault-ca.crt

  # Temporary lab/debug workaround only:
  export VAULT_SKIP_VERIFY=true
  ```

### C. `connection refused` or Timeout from Remote Hosts
- **Causes:**
  1. Container is stopped or crashing.
  2. Host firewall is blocking port `8200` (or `8201-8203`, `8404`).
  3. Listener in `vault.hcl` is bound to `127.0.0.1:8200` instead of `0.0.0.0:8200`.
  4. `VAULT_API_ADDR` still points to `127.0.0.1`, causing standby-to-leader redirects to fail on remote clients.
- **Solution:**
  ```bash
  # Check listening ports on the host
  ss -tlnp | grep -E '8200|8201|8202|8203|8404'

  # Open firewall ports (Ubuntu/Debian UFW)
  sudo ufw allow 8200/tcp
  sudo ufw allow 8201:8203/tcp
  sudo ufw allow 8404/tcp

  # Restart with the correct LAN/Public host IP
  ./start.sh multi --host-ip <YOUR_SERVER_IP> --auto-init
  ```

### D. `Bind for 0.0.0.0:8200 failed: port is already allocated`
- **Cause:** Single Node and Multi Node modes are running at the same time, or another process is already using port `8200`.
- **Solution:**
  ```bash
  # Identify what is bound to port 8200
  sudo ss -tlnp | grep :8200
  docker ps --filter "publish=8200"

  # Stop conflicting Vault containers first
  ./stop.sh all
  ```

---

## 14. Seal, Unseal & Initialization Issues

### A. `Vault is sealed` (HTTP `503`) After Container Restart / Host Reboot
- **Cause:** This is **expected security behavior** in Vault. Whenever a Vault process stops or restarts, the Master Key is wiped from memory, so Vault starts back in a **Sealed** state (unless Auto-Unseal is configured with AWS KMS/GCP KMS/Azure Key Vault/Transit).
- **Solution:**
  - **Quick method in this repo:**
    ```bash
    ./start.sh single --auto-init   # or multi
    ```
  - **Manual method (3 distinct unseal keys):**
    ```bash
    vault operator unseal <KEY_1>
    vault operator unseal <KEY_2>
    vault operator unseal <KEY_3>
    ```
  - In Multi Node mode, **every restarted node** (`vault-1`, `vault-2`, `vault-3`) must be unsealed individually.

### B. `Vault is not initialized` (HTTP `501`)
- **Cause:** Raft storage is empty (brand-new startup or after `./stop.sh --clean`).
- **Solution:**
  - Run `vault operator init` (in Multi Node mode, **initialize only 1 node**, e.g. `vault-1`, then `raft join` and unseal the remaining nodes!).
  - **Never** run `vault operator init` on `vault-2` or `vault-3` if `vault-1` is already initialized — doing so creates separate clusters (split-brain).

### C. Wrong Unseal Key Entered (`failed to unseal`)
- **Symptom:** Unseal progress stalls or throws `invalid key`.
- **Solution:**
  ```bash
  # Reset unseal progress and start again from key #1
  vault operator unseal -reset
  ```

### D. Lost Root Token vs Lost Unseal Keys
| Scenario | Recoverable? | Solution |
| :--- | :---: | :--- |
| **Root Token lost**, Unseal Keys available | **Yes** | Follow the [`vault operator generate-root`](#generate-a-new-root-token-if-the-root-token-was-lost-or-revoked) procedure. |
| **Unseal Keys lost** (< threshold) and Vault is **Sealed** | **No** | Encrypted data is mathematically unrecoverable. Restore from backup or re-initialize (in lab: `./stop.sh all --clean`). |
| **Unseal Keys lost**, but Vault is still **Unsealed** | **Act Fast!** | Export/back up critical secrets before restarting; if you still have threshold keys, run `vault operator rekey`. |

---

## 15. Multi Node HA, Raft Cluster & Lost Quorum Issues

### A. Standby Node Fails to Join Leader (`failed to join raft cluster`)
- **Common Causes:**
  1. Leader (`vault-1`) is not initialized yet or is still **Sealed**.
  2. The standby node (`vault-2`/`vault-3`) was accidentally initialized independently and has a different Cluster ID.
  3. Container DNS/network issue or cluster port `8201` is blocked.
- **Diagnosis & Solution:**
  ```bash
  # 1. Confirm vault-1 has Initialized=true and Sealed=false
  docker exec vault-1 vault status

  # 2. Test connectivity from vault-2 to vault-1
  docker exec vault-2 wget -qO- http://vault-1:8200/v1/sys/health

  # 3. Join manually, then unseal
  docker exec vault-2 vault operator raft join http://vault-1:8200
  docker exec vault-2 vault operator unseal <KEY_1>
  docker exec vault-2 vault operator unseal <KEY_2>
  docker exec vault-2 vault operator unseal <KEY_3>

  # 4. If vault-2 already has a conflicting cluster ID (initialized by mistake):
  # Stop vault-2, delete only node2's volume, then recreate & join
  docker stop vault-2 && docker rm vault-2
  docker volume rm vault_node2_data
  docker compose -f docker-compose.multi.yml up -d vault-2
  ```

### B. Lost Quorum (2 of 3 Nodes Down — Cluster Has No Leader)
- **Symptom:**
  - Logs show: `failed to contact quorum of nodes`, `no cluster leader`, `election timeout`.
  - A 3-node cluster requires at least **2 healthy nodes** (quorum = `(N / 2) + 1`, rounded down). If 2 nodes fail permanently and only 1 node (`vault-1`) remains, the cluster **cannot elect a leader** and rejects all write/login operations.
- **Solution 1 (If another node is only temporarily down):**
  Start at least 1 other node and unseal it:
  ```bash
  docker start vault-2
  # Unseal vault-2 to restore 2/3 quorum
  ```
- **Solution 2 (Emergency `peers.json` Recovery — If 2 nodes are PERMANENTLY lost):**
  > **Warning:** Only perform this if the other 2 nodes cannot be recovered!
  1. Stop the surviving node (`vault-1`):
     ```bash
     docker stop vault-1
     ```
  2. Create `/vault/file/raft/peers.json` inside `vault_node1_data` containing only the surviving node (address must use `cluster_address` port `8201`):
     ```bash
     docker run --rm -v vault_node1_data:/vault/file alpine sh -c '
       cat <<EOF > /vault/file/raft/peers.json
     [
       {
         "id": "vault-1",
         "address": "vault-1:8201",
         "non_voter": false
       }
     ]
     EOF
       chown 100:1000 /vault/file/raft/peers.json
     '
     ```
  3. Start `vault-1` again and unseal it. Vault will automatically ingest `peers.json`, restore a 1-node quorum, and remove `peers.json`.
  4. Once `vault-1` is the Active Leader again, start `vault-2` & `vault-3` with clean volumes so they rejoin the cluster.

### C. Dead/Removed Node Still Listed in `raft list-peers`
- **Symptom:** `vault operator raft list-peers` still shows a decommissioned node, distorting quorum calculations.
- **Solution:**
  ```bash
  vault operator raft remove-peer <DEAD_NODE_ID>
  ```

### D. Active Leader Stuck / Planned Leader Maintenance
- **Solution:** Gracefully transfer leadership before performing maintenance:
  ```bash
  vault operator step-down
  # Confirm leadership moved to another node
  vault operator raft list-peers
  ```

---

## 16. HAProxy Load Balancer Issues

### A. `503 Service Unavailable` on `http://<HOST_IP>:8200`
- **Symptom:** Requests to port `8200` return `503 Service Unavailable - No server is available to handle this request`.
- **Cause:** Per [`config/multi/haproxy.cfg`](./config/multi/haproxy.cfg), HAProxy **only** marks a backend `UP` when `/v1/sys/health` returns HTTP **`200`** (Active & Unsealed). If all nodes are Sealed (`503`), Uninitialized (`501`), or lack a Leader (`429`), every backend appears `DOWN`.
- **Diagnosis & Solution:**
  ```bash
  # 1. Open the HAProxy Stats dashboard in a browser:
  #    http://<HOST_IP>:8404/stats

  # 2. Check each node's health directly on ports 8201, 8202, 8203
  for p in 8201 8202 8203; do
    echo -n "Node port $p -> HTTP "
    curl -s -o /dev/null -w "%{http_code}\n" "http://127.0.0.1:$p/v1/sys/health"
  done

  # 3. Inspect HAProxy logs
  docker logs --tail=50 vault-haproxy

  # 4. Unseal any sealed nodes (or run ./start.sh multi --auto-init)
  ```

### B. HAProxy Fails to Start / Crash-Looping
- **Solution:** Validate `haproxy.cfg` syntax directly with the HAProxy container image:
  ```bash
  docker run --rm -v "$(pwd)/config/multi/haproxy.cfg:/usr/local/etc/haproxy/haproxy.cfg:ro" \
    haproxy:3.0-alpine haproxy -c -f /usr/local/etc/haproxy/haproxy.cfg
  ```

---

## 17. `403 permission denied`, Token & Policy Issues

### A. `Error making API request. Code: 403. Errors: * permission denied`
- **Most Common Causes:**
  1. **Wrong KV v2 path in the ACL Policy** (most frequent mistake!):
     - Wrong: `path "secret/app/*"`
     - Correct: `path "secret/data/app/*"` (for read/write/update) and `path "secret/metadata/app/*"` (for listing/metadata).
  2. Policy is missing the `list` capability when navigating folders in the Web UI.
  3. Token is expired or revoked.
  4. Wrong `VAULT_NAMESPACE` (Enterprise only).
- **Quick Debugging Steps:**
  ```bash
  # 1. Verify the token is valid and check which policies are attached
  vault token lookup

  # 2. Check exact capabilities on the failing path
  vault token capabilities secret/data/app/prod
  # If output is "deny", the attached policies do not grant access!

  # 3. Read the attached policy definition
  vault policy read <POLICY_NAME>
  ```

### B. `missing client token` or `bad token`
- **Solution:**
  ```bash
  # Check if VAULT_TOKEN is set or ~/.vault-token exists
  env | grep VAULT
  ls -la ~/.vault-token

  # Re-authenticate to obtain a fresh token
  vault login
  ```

---

## 18. Storage, Volume Permissions, `mlock` & Disk Full Issues

### A. `open /vault/file/vault.db: permission denied` or Audit Log `permission denied`
- **Cause:** Inside the official `hashicorp/vault` container, Vault runs as non-root user `vault` (**UID `100`**, **GID `1000`**). Host bind-mounted directories owned by `root:root` will fail with permission denied.
- **Solution:**
  ```bash
  # Fix ownership of host bind-mounted directories (UID 100, GID 1000)
  sudo chown -R 100:1000 /path/to/data-or-logs-dir
  ```

### B. `Error initializing core: error locking memory` (`mlock`)
- **Cause:** The container lacks the Linux `IPC_LOCK` capability while `disable_mlock` is set to `false`.
- **Solution:**
  - Ensure `disable_mlock = true` is set in your HCL config (`config/*/vault*.hcl`).
  - Note: For **Raft Integrated Storage** and **Vault 2.x**, `disable_mlock = true` is the **official HashiCorp recommendation** (because BoltDB/Raft uses `mmap`). Simply disable swap at the production host OS level (`sudo swapoff -a`).

### C. Disk Full / Raft Database (`vault.db`) Growing Too Large
- **Common Causes:**
  1. Unrotated audit logs growing indefinitely.
  2. Huge number of active tokens/leases never revoked (*lease explosion*).
  3. Unbounded KV v2 secret versions (`max_versions` not set).
- **Solution:**
  ```bash
  # 1. Check disk & file sizes inside the container
  docker exec vault-1 df -h /vault/file
  docker exec vault-1 ls -lh /vault/file /vault/file/raft

  # 2. Cap KV v2 version history
  vault write secret/config max_versions=10

  # 3. After rotating/truncating a file audit log, send SIGHUP so Vault reopens the log file descriptor:
  docker kill -s HUP vault-1
  ```

---

## 19. Dynamic Secrets & Lease Explosion Issues

### A. Vault Slowing Down, High CPU/RAM, or `lease count exceeds limit`
- **Cause:** Applications or CI pipelines repeatedly create new tokens or dynamic DB credentials in a tight loop without caching/renewing them, piling up hundreds of thousands of leases in storage.
- **Diagnosis & Solution:**
  ```bash
  # 1. Check active lease/token counts via metrics
  vault read -format=json sys/metrics | jq '.Gauges[] | select(.Name | contains("lease") or contains("token"))'

  # 2. Identify which prefix holds the most leases
  vault list sys/leases/lookup/
  vault list sys/leases/lookup/database/creds/

  # 3. Bulk-revoke problematic leases by prefix
  vault lease revoke -prefix database/creds/app-readonly

  # 4. If the target database is overloaded/down, add -force
  vault lease revoke -prefix -force database/creds/app-readonly
  ```
- **Prevention:** Keep `default_ttl` short (e.g., `15m`–`1h`), use **Vault Agent** for client-side caching & automatic renewal, and audit login calls in application code.

### B. Database Secrets Engine Fails to Create or Drop Users
- **Symptom:** `error creating database object` or `connection refused` on `vault read database/creds/...`.
- **Diagnosis & Solution:**
  1. Verify the Vault container can reach the target database host & port (Docker network & firewall).
  2. Verify the DB root/admin user configured in Vault has `CREATEROLE` / `CREATE USER` and `GRANT` privileges.
  3. Review `creation_statements` & `revocation_statements` (in PostgreSQL, a role that still owns objects or has active connections often fails `DROP ROLE`).
  4. Reset the database plugin connection if the DB recently restarted:
     ```bash
     vault write -f database/reset/<DB_CONFIG_NAME>
     ```

---

## 20. Audit Device Issues (Vault Blocking All Requests)

### Critical Symptom: `failed to audit request` / All Requests Rejected (`500`)
- **Cause:** By security design (*fail-closed*), **if every enabled audit device fails to write** (e.g., disk 100% full, unwritable path, or unreachable syslog server), **Vault intentionally blocks ALL requests** (except health/seal endpoints).
- **Quick Recovery:**
  1. Inspect container logs (`docker logs --tail=50 vault-1`) to identify the audit write failure.
  2. Free up disk space or fix audit directory ownership (`chown 100:1000`), then send `SIGHUP` so Vault reopens the log file:
     ```bash
     docker kill -s HUP vault-1
     ```
  3. **Production Best Practice:** Always configure **at least 2 audit devices** (e.g., `file` + `syslog` or `stdout`). Vault continues serving requests as long as **at least 1** audit device succeeds.

---

## 21. Quick Reference Table of Vault HTTP Status Codes

| HTTP Code | Meaning in Vault | First Troubleshooting Step |
| :---: | :--- | :--- |
| **`200`** | Success (or on `/v1/sys/health`: Initialized, Unsealed, **Active Leader**). | Normal — no error. |
| **`204`** | Success with empty response body (e.g., `write` / `delete` operations). | Normal. |
| **`400`** | Bad Request (invalid parameters, malformed JSON, or unsupported payload). | Check JSON payload format, field names, and API path documentation. |
| **`403`** | Forbidden (`permission denied`). | Run `vault token lookup` & `vault token capabilities <path>`; verify `/data/` on KV v2. |
| **`404`** | Path not found, or secret does not exist / was deleted. | Run `vault secrets list` and verify the mount path & KV version. |
| **`429`** | On `/v1/sys/health`: node is **Unsealed & Standby**. On other endpoints: rate limit exceeded. | Normal for Standby Nodes; route traffic to Active Leader / HAProxy (`:8200`). |
| **`472`** | Disaster Recovery (DR) replication secondary & active (Enterprise). | Normal for DR secondary. |
| **`473`** | Performance Standby node (Enterprise). | Normal for Performance Standby. |
| **`500`** | Internal Server Error (all audit devices failing, plugin crash, storage I/O error). | Immediately check `docker logs` for stack traces / audit / storage errors. |
| **`501`** | Vault is **Not Initialized** (or endpoint not implemented). | Run `vault operator init` (on 1 node only for a fresh cluster). |
| **`502`** | Bad Gateway (upstream/external plugin or proxy communication failure). | Check connectivity to external targets (DB/Cloud KMS/LDAP) or HAProxy backends. |
| **`503`** | Vault is **Sealed**, in maintenance, or HAProxy has no healthy Active backend. | Run `vault status` on each node; unseal nodes and verify Raft quorum. |
