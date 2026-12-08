terraform {
  required_version = ">= 1.5"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.35"
    }
  }

  # State lives in a bucket inside the evaluated project.
  backend "gcs" {
    bucket = "adaptive6-evaluation-package-[PROJECT_ID]" # Replace [PROJECT_ID] with your GCP project ID
    prefix = "terraform/state"
  }
}
