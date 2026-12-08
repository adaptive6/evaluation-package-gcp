# Every resource below is a non-production example with a cost-saving issue that Adaptive6 opens once
# the project's billing export has a day or two of data. All resources are labelled non-production.

# ---------------------------------------------------------------------------------------------------
# Network (shared)
# ---------------------------------------------------------------------------------------------------

resource "google_compute_network" "main" {
  name                    = "${local.prefix}-vpc-001"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "main" {
  name                     = "${local.prefix}-subnet-001"
  region                   = var.region
  network                  = google_compute_network.main.id
  ip_cidr_range            = "10.0.0.0/20"
  private_ip_google_access = true

  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = "10.4.0.0/14"
  }

  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = "10.8.0.0/20"
  }
}

# ---------------------------------------------------------------------------------------------------
# Compute
# ---------------------------------------------------------------------------------------------------

# Older n1 machine type, on demand, with a Premium-tier external IP: Adaptive6 opens issues to move it to
# a newer or Spot machine type, and to downsize it once utilization data arrives.
resource "google_compute_instance" "example" {
  name         = "${local.prefix}-vm-001"
  machine_type = "n1-standard-2"
  zone         = var.zone
  labels       = local.labels

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
      type  = "pd-ssd"
      size  = 20
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.main.id

    access_config {
      network_tier = "PREMIUM"
    }
  }
}

# SSD disk attached to nothing: Adaptive6 opens issues to delete it or move it to a cheaper disk type.
resource "google_compute_disk" "unattached" {
  name   = "${local.prefix}-disk-unattached"
  type   = "pd-ssd"
  zone   = var.zone
  size   = 100
  labels = local.labels
}

# Fixed-size instance group with no autoscaler, on an older machine type: Adaptive6 opens issues to add
# autoscaling and move to a newer machine type.
resource "google_compute_instance_template" "mig" {
  name_prefix  = "${local.prefix}-tpl-"
  machine_type = "n1-standard-1"
  region       = var.region
  labels       = local.labels

  disk {
    source_image = "debian-cloud/debian-12"
    auto_delete  = true
    boot         = true
    disk_type    = "pd-standard"
    disk_size_gb = 10
  }

  network_interface {
    subnetwork = google_compute_subnetwork.main.id
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "google_compute_instance_group_manager" "fixed" {
  name               = "${local.prefix}-mig-001"
  zone               = var.zone
  base_instance_name = "${local.prefix}-mig"
  target_size        = 2

  version {
    instance_template = google_compute_instance_template.mig.id
  }
}

# ---------------------------------------------------------------------------------------------------
# Kubernetes
# ---------------------------------------------------------------------------------------------------

# GKE cluster with workload logging on and an on-demand x86 node pool: Adaptive6 opens issues on logging,
# autoscaling, and Spot or Arm nodes. The most expensive block here; set enable_gke = false to skip it.
resource "google_container_cluster" "example" {
  count               = var.enable_gke ? 1 : 0
  name                = "${local.prefix}-gke"
  location            = var.zone
  network             = google_compute_network.main.id
  subnetwork          = google_compute_subnetwork.main.id
  deletion_protection = false
  resource_labels     = local.labels

  # Node pools are managed below.
  remove_default_node_pool = true
  initial_node_count       = 1

  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"
    services_secondary_range_name = "services"
  }

  logging_config {
    enable_components = ["SYSTEM_COMPONENTS", "WORKLOADS"]
  }

  cluster_autoscaling {
    enabled             = false
    autoscaling_profile = "BALANCED"
  }
}

# The nodes run as a dedicated account with only what GKE nodes need, not the project's default
# Compute Engine account, which often has Editor.
resource "google_service_account" "gke_nodes" {
  count        = var.enable_gke ? 1 : 0
  account_id   = "${local.prefix}-gke-nodes"
  display_name = "GKE nodes for the evaluation package"
}

resource "google_project_iam_member" "gke_nodes" {
  count   = var.enable_gke ? 1 : 0
  project = var.project_id
  role    = "roles/container.defaultNodeServiceAccount"
  member  = "serviceAccount:${google_service_account.gke_nodes[0].email}"
}

resource "google_container_node_pool" "user" {
  count              = var.enable_gke ? 1 : 0
  name               = "user"
  location           = var.zone
  cluster            = google_container_cluster.example[0].name
  initial_node_count = 2

  autoscaling {
    min_node_count = 1
    max_node_count = 3
  }

  node_config {
    machine_type    = "n2-standard-2"
    spot            = false
    disk_size_gb    = 50
    labels          = local.labels
    oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]
    service_account = google_service_account.gke_nodes[0].email
  }

  # IAM takes a moment to propagate.
  depends_on = [google_project_iam_member.gke_nodes]
}

# Keeps both nodes in use, so the pool does not scale down to one node. The pods request almost nothing.
resource "kubernetes_deployment_v1" "hold_two_nodes" {
  count = var.enable_gke ? 1 : 0

  metadata {
    name      = "${local.prefix}-hold-two-nodes"
    namespace = "default"
  }

  spec {
    replicas = 2

    selector {
      match_labels = { app = "hold-two-nodes" }
    }

    template {
      metadata {
        labels = { app = "hold-two-nodes" }
      }

      spec {
        affinity {
          pod_anti_affinity {
            required_during_scheduling_ignored_during_execution {
              topology_key = "kubernetes.io/hostname"
              label_selector {
                match_labels = { app = "hold-two-nodes" }
              }
            }
          }
        }

        container {
          name  = "pause"
          image = "registry.k8s.io/pause:3.10"

          resources {
            requests = {
              cpu    = "10m"
              memory = "16Mi"
            }
          }
        }
      }
    }
  }

  depends_on = [google_container_node_pool.user]
}

# ---------------------------------------------------------------------------------------------------
# Databases
# ---------------------------------------------------------------------------------------------------

resource "random_id" "suffix" {
  byte_length = 3
}

# Root password for the database below; nothing connects to it.
resource "random_password" "mysql_root" {
  length  = 24
  special = false
}

# MySQL 5.7 with regional high availability and SSD storage in non-production: Adaptive6 opens issues on
# the engine version, high availability, storage type and, once utilization data arrives, instance size.
resource "google_sql_database_instance" "mysql57" {
  name                = "${local.prefix}-sql-001-${random_id.suffix.hex}"
  database_version    = "MYSQL_5_7"
  root_password       = random_password.mysql_root.result
  region              = var.region
  deletion_protection = false

  settings {
    tier              = "db-custom-1-3840"
    edition           = "ENTERPRISE"
    availability_type = "REGIONAL"
    disk_type         = "PD_SSD"
    disk_size         = 201 # Kept above 200 GB on purpose; do not lower it
    user_labels       = local.labels

    backup_configuration {
      enabled            = true
      binary_log_enabled = true
    }
  }
}

# Memorystore on the high-availability tier in non-production: Adaptive6 opens an issue to drop high
# availability.
resource "google_redis_instance" "example" {
  name               = "${local.prefix}-redis-001"
  tier               = "STANDARD_HA"
  memory_size_gb     = 1
  region             = var.region
  authorized_network = google_compute_network.main.id
  redis_version      = "REDIS_6_X"
  labels             = local.labels
}

# BigQuery dataset and partitioned table with no expiration: Adaptive6 opens issues to set one. Both are
# empty, so they cost nothing.
resource "google_bigquery_dataset" "example" {
  dataset_id                 = "adaptive6_playbook"
  location                   = "US"
  delete_contents_on_destroy = true
  labels                     = local.labels
}

resource "google_bigquery_table" "partitioned" {
  dataset_id          = google_bigquery_dataset.example.dataset_id
  table_id            = "events"
  deletion_protection = false
  labels              = local.labels

  time_partitioning {
    type  = "DAY"
    field = "event_time"
  }

  schema = jsonencode([
    { name = "event_time", type = "TIMESTAMP", mode = "REQUIRED" },
    { name = "payload", type = "STRING", mode = "NULLABLE" },
  ])
}

# ---------------------------------------------------------------------------------------------------
# Storage
# ---------------------------------------------------------------------------------------------------

# Multi-region bucket with no lifecycle rule in non-production: Adaptive6 opens issues to add a lifecycle
# rule and use a single region.
resource "google_storage_bucket" "example" {
  name                        = "${local.prefix}-bucket-${var.project_id}"
  location                    = "US"
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true
  labels                      = local.labels
}

# Lifecycle rule on old versions while versioning is off, so it never applies: Adaptive6 opens an issue on it.
resource "google_storage_bucket" "ineffective_lifecycle" {
  name                        = "${local.prefix}-bucket-lc-${var.project_id}"
  location                    = var.region
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true
  labels                      = local.labels

  versioning {
    enabled = false
  }

  lifecycle_rule {
    action {
      type = "Delete"
    }
    condition {
      age                = 30
      num_newer_versions = 3
    }
  }
}

# ---------------------------------------------------------------------------------------------------
# Serverless
# ---------------------------------------------------------------------------------------------------

# Cloud Run service with a minimum instance and two containers in non-production: Adaptive6 opens issues on
# both.
resource "google_cloud_run_v2_service" "example" {
  name                = "${local.prefix}-run"
  location            = var.region
  deletion_protection = false
  labels              = local.labels

  template {
    scaling {
      min_instance_count = 1
      max_instance_count = 2
    }

    containers {
      name  = "app"
      image = "us-docker.pkg.dev/cloudrun/container/hello"

      ports {
        container_port = 8080
      }
    }

    containers {
      name  = "sidecar"
      image = "us-docker.pkg.dev/cloudrun/container/hello"

      env {
        name  = "PORT"
        value = "8081"
      }
    }
  }
}
