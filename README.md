# Adaptive6 Evaluation Package — GCP

This package deploys a set of deliberately misconfigured, non-production resources into one GCP project so that Adaptive6 opens cost-saving issues on them. Adaptive6 Cloud to Code links each resource back to this repository and opens fix pull requests.

Nothing in here serves traffic. Every resource is labelled `environment = non-production`, `owner = adaptive6`, `project = adaptive6-evaluation-package`.

## Prerequisites

- Terraform 1.5 or newer
- `gcloud` authenticated as a user with Owner (or Editor plus Project IAM Admin) on the project
- Billing export to BigQuery enabled on the billing account (Adaptive6 uses it to calculate costs and savings)
- APIs: the package enables nothing itself, so enable these first:

```bash
gcloud services enable compute.googleapis.com container.googleapis.com sqladmin.googleapis.com \
  redis.googleapis.com bigquery.googleapis.com storage.googleapis.com \
  cloudfunctions.googleapis.com cloudbuild.googleapis.com run.googleapis.com \
  iam.googleapis.com cloudresourcemanager.googleapis.com \
  --project <PROJECT_ID>
```

## Setup

1. Click **Use this template** to create your own copy of this repository in your GitHub organization, and make every edit below in your copy. Cloud to Code reads `backend.tf` from it.
2. Create the state bucket in the project (the name must match `backend.tf`):
   ```bash
   gcloud storage buckets create gs://adaptive6-evaluation-package-<PROJECT_ID> --project <PROJECT_ID> \
     --location us-central1 --uniform-bucket-level-access --public-access-prevention
   ```
3. Replace `[PROJECT_ID]` in `backend.tf` with your project ID.
4. Copy `terraform.tfvars.example` to `terraform.tfvars` and set `project_id`.
5. Apply:
   ```bash
   terraform init
   terraform apply
   ```
   Cloud SQL takes 10–20 minutes.

## Cloud to Code

1. Install the GitHub app and connect your copy of this repository.
2. In the dashboard, Settings → Cloud to Code → Add deployment: this repository, branch `main`, entry point `/`, cloud GCP. The bucket and prefix come from `backend.tf`.
3. After the next daily pull, the resources show **Managed by code** with a link here, and issues that carry a Terraform fix (the `google_compute_instance` machine type, the Cloud SQL tier) get an **Open pull request** action.

## Resources and monthly cost

Issues that depend on cost appear once the billing export has its first rows, usually one to two days after `apply`.

Approximate list prices, us-central1, running 24/7:

| Block | USD / month |
|---|---|
| VM n1-standard-2 + 20 GB pd-ssd + Premium external IP | 60 |
| Unattached 100 GB pd-ssd | 17 |
| MIG, 2 × n1-standard-1 | 50 |
| GKE zonal cluster (free tier) + 2 × n2-standard-2 | 142 |
| Cloud SQL MySQL 5.7, db-custom-1-3840, regional HA, 201 GB SSD | 165 |
| Memorystore 1 GB STANDARD_HA | 39 |
| Cloud Run, 1 min instance, 2 containers | 20 |
| BigQuery, buckets | ~1 |
| **Total** | **~494 (~16.5 / day)** |
| without GKE (`enable_gke = false`) | ~353 (~12 / day) |

To turn GKE off on a package that is already applied, first remove the workload on the cluster, then apply with `enable_gke = false`:

```bash
terraform destroy -target=kubernetes_deployment_v1.hold_two_nodes
```

## Teardown

```bash
terraform destroy
```
`deletion_protection` is off everywhere and the buckets have `force_destroy`, so this removes everything the package created. The state bucket stays; delete it by hand if you no longer need it.
