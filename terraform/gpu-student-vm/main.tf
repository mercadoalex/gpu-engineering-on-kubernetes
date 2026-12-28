# One A100 VM for ONE student. The student is admin of their own single-node
# k3s cluster, so they can turn MIG on and partition the GPU.
# The VM deletes itself after ttl_hours (max_run_duration + DELETE).

resource "google_compute_firewall" "api" {
  count         = var.allowed_cidr == "" ? 0 : 1
  name          = "gpu-student-${var.student}-api"
  network       = "gpu-students"
  source_ranges = [var.allowed_cidr]
  target_tags   = ["gpu-student-${var.student}"]

  allow {
    protocol = "tcp"
    ports    = ["6443"]
  }
}

resource "google_compute_instance" "vm" {
  name         = "gpu-student-${var.student}"
  zone         = var.zone
  machine_type = var.machine_type
  tags         = ["gpu-student-${var.student}"]

  boot_disk {
    initialize_params {
      image = var.boot_image
      size  = 200
    }
  }

  network_interface {
    subnetwork         = var.subnetwork
    subnetwork_project = var.project_id
    access_config {} # public IP for egress only; no ingress rule allows it
  }

  scheduling {
    provisioning_model          = var.spot ? "SPOT" : "STANDARD"
    preemptible                 = var.spot
    automatic_restart           = false
    on_host_maintenance         = "TERMINATE"
    instance_termination_action = "DELETE"
    max_run_duration {
      seconds = var.ttl_hours * 3600
    }
  }

  # No service_account block on purpose: the VM gets NO Google identity, so
  # nobody on it (not even root) can call Google Cloud APIs, extend its
  # lifetime, or create VMs. Check: gcloud compute instances describe
  # gpu-student-NAME --format="value(serviceAccounts)" must print nothing.

  metadata = {
    ts-key       = var.tailscale_auth_key # one-use key, useless after first boot
    enable-mig   = tostring(var.enable_mig)
    student-mode = var.student_mode
    student-k8s  = file("${path.module}/restricted.yaml")
    fetch-model  = file("${path.module}/fetch-model.sh")
  }

  metadata_startup_script = file("${path.module}/startup.sh")

  labels = {
    course  = "gpu-k8s"
    student = var.student
  }
}
