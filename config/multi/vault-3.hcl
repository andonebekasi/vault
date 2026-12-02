# HashiCorp Vault - Multi Node HA Cluster (Node 3)
ui            = true
disable_mlock = true
cluster_name  = "vault-ha-cluster"

storage "raft" {
  path    = "/vault/file"
  node_id = "vault-3"

  retry_join {
    leader_api_addr = "http://vault-1:8200"
  }
  retry_join {
    leader_api_addr = "http://vault-2:8200"
  }
}

listener "tcp" {
  address         = "0.0.0.0:8200"
  cluster_address = "0.0.0.0:8201"
  tls_disable     = true
}
