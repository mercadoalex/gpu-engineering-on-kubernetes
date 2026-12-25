output "get_credentials" {
  value = "gcloud container clusters get-credentials ${google_container_cluster.gpu.name} --zone ${var.zone} --project ${var.project_id}"
}

output "endpoint" {
  value = google_container_cluster.gpu.endpoint
}
