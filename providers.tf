provider "google" {
  project = var.project_id
  region  = var.region
  zone    = var.zone
}

# Reaches the package's GKE cluster to hold its node pool at two nodes (google_container_node_pool.user).
# With enable_gke = false nothing uses it.
# Terraform saves this data source in the state, including a short-lived (about one hour) access token of the account that runs it.
data "google_client_config" "current" {}

provider "kubernetes" {
  host                   = var.enable_gke ? "https://${google_container_cluster.example[0].endpoint}" : null
  token                  = data.google_client_config.current.access_token
  cluster_ca_certificate = var.enable_gke ? base64decode(google_container_cluster.example[0].master_auth[0].cluster_ca_certificate) : null
}
