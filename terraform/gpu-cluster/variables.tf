variable "project_id" {
  type        = string
  description = "GCP project ID (literal id, not the name)."
}

variable "region" {
  type    = string
  default = "us-central1"
}

variable "zone" {
  type        = string
  default     = "us-central1-a"
  description = "Zone must have L4 GPUs. us-central1-a does."
}

variable "cluster_name" {
  type    = string
  default = "gpu-course"
}

variable "gpu_machine_type" {
  type        = string
  default     = "g2-standard-4"
  description = "g2-standard-4 = 1 x NVIDIA L4 (24 GB)."
}

variable "gpu_spot" {
  type        = bool
  default     = true
  description = "Spot nodes cost about 60-70% less. They can be taken away at any time."
}

variable "gpu_max_nodes" {
  type        = number
  default     = 1
  description = "Hard cap on GPU nodes. Each one costs money while on."
}

variable "authorized_cidrs" {
  type = list(object({
    cidr = string
    name = string
  }))
  default     = [{ cidr = "0.0.0.0/0", name = "open-for-class" }]
  description = "Who can reach the Kubernetes API. Narrow this when you know the Iximiuz IP range."
}

variable "billing_account" {
  type        = string
  default     = ""
  description = "Billing account ID. If set, a budget alert is created."
}

variable "budget_usd" {
  type    = number
  default = 20
}
