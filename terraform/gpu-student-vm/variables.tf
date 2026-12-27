variable "project_id" { type = string }

variable "zone" {
  type        = string
  default     = "us-central1-a"
  description = "Zone with A100 40GB. Check your quota first."
}

variable "student" {
  type        = string
  description = "Short lowercase name, e.g. alice."
}

variable "ttl_hours" {
  type        = number
  default     = 3
  description = "The VM deletes itself after this many hours. Hard stop."
  validation {
    condition     = var.ttl_hours >= 1 && var.ttl_hours <= 4 && floor(var.ttl_hours) == var.ttl_hours
    error_message = "ttl_hours must be a whole number from 1 to 4 (course cap per session)."
  }
}

variable "machine_type" {
  type    = string
  default = "a2-highgpu-1g" # 1 x A100 40GB, MIG capable
}

variable "spot" {
  type    = bool
  default = true
}

variable "allowed_cidr" {
  type        = string
  default     = ""
  description = "Plan A only: open 6443 to this /32. Leave empty when using Tailscale (no open port)."
}

variable "tailscale_auth_key" {
  type        = string
  default     = ""
  sensitive   = true
  description = "One-use, ephemeral Tailscale key. Pass with TF_VAR_tailscale_auth_key. Never commit."
}

variable "boot_image" {
  type        = string
  default     = "projects/ubuntu-os-cloud/global/images/family/ubuntu-2204-lts"
  description = "Boot image. new-student.sh uses the pre-baked family gpu-course-vm when it exists (see image/)."
}

variable "subnetwork" {
  type        = string
  default     = "gpu-students-us-central1"
  description = "Created by terraform/gpu-network. No internal allow rule, so student VMs are isolated."
}

variable "enable_mig" {
  type        = bool
  default     = true
  description = "Turn MIG mode on at first boot (one reboot). Ignored on GPUs without MIG, like the L4."
}

variable "student_mode" {
  type        = string
  default     = "admin"
  description = "admin: Tailscale SSH + sudo + k3s admin kubeconfig. restricted: no shell, ServiceAccount token, policies from restricted.yaml."
  validation {
    condition     = contains(["admin", "restricted"], var.student_mode)
    error_message = "student_mode must be admin or restricted."
  }
}
