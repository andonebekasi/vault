# HashiCorp Vault - Single Node Configuration (Integrated Storage / Raft)
ui            = true
disable_mlock = true
cluster_name  = "vault-single-cluster"

storage "raft" {
  path    = "/vault/file"
  node_id = "vault-single"
}

listener "tcp" {
  address         = "0.0.0.0:8200"
  cluster_address = "0.0.0.0:8201"
  tls_disable     = true
}

# Catatan: api_addr dan cluster_addr diset via environment variable
# VAULT_API_ADDR & VAULT_CLUSTER_ADDR di docker-compose.single.yml
# agar dinamis sesuai VAULT_HOST_IP untuk akses dari host lain.
