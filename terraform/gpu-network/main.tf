# Private network for the student GPU VMs. Apply ONCE per project.
#
# Isolation: this network has NO "allow internal" rule, so student VMs cannot
# reach each other. GCP's implied rules deny all ingress and allow all egress.
# The only ingress is SSH from Google IAP, for the course admin to debug
# (gcloud compute ssh --tunnel-through-iap). Students come in over Tailscale.

resource "google_compute_network" "students" {
  name                    = "gpu-students"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "students" {
  name          = "gpu-students-${var.region}"
  region        = var.region
  network       = google_compute_network.students.id
  ip_cidr_range = "10.50.0.0/24"
}

resource "google_compute_firewall" "iap_ssh" {
  name          = "gpu-students-iap-ssh"
  network       = google_compute_network.students.name
  source_ranges = ["35.235.240.0/20"] # Google IAP range
  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

output "subnetwork" { value = google_compute_subnetwork.students.name }
