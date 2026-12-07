resource "google_service_account" "velero" {
  account_id   = "velero"
  display_name = "Velero"
}

resource "google_storage_bucket_iam_member" "velero" {
  bucket = "${local.project_id}-velero" # in kms/, so destroying the cluster leaves the backups
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:${google_service_account.velero.email}"
}

# KSA velero/velero may act as this GSA. No key is ever created.
resource "google_service_account_iam_member" "velero_wi" {
  service_account_id = google_service_account.velero.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${local.project_id}.svc.id.goog[velero/velero]"
}

# signBlob on itself, for the signed URLs behind `velero backup logs/download`
resource "google_service_account_iam_member" "velero_sign" {
  service_account_id = google_service_account.velero.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = "serviceAccount:${google_service_account.velero.email}"
}
