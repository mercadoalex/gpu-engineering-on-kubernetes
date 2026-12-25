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
  description = "Only this address may reach the API (6443). Use the lab's public IP /32."
}

variable "boot_image" {
  type        = string
  default     = "projects/ubuntu-os-cloud/global/images/family/ubuntu-2204-lts"
  description = "Replace with a pre-baked image (driver + k3s + GPU Operator images) so the lab is ready in minutes."
}
