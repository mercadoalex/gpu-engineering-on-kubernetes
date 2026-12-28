# Pre-baked image for the student GPU VMs (A100 or L4).
# Removes the slow first boot: driver, nvidia-smi, container toolkit,
# Tailscale, k3s and the GPU Operator images are already inside.
#
# Build (from this folder, on the admin Mac):
#   packer init .
#   packer build .
# The builder is a cheap CPU VM (no GPU needed) in the gpu-students network,
# reached over Google IAP. It is deleted at the end. Output: image family
# "gpu-course-vm" in the course project.

packer {
  required_plugins {
    googlecompute = {
      version = ">= 1.1.0"
      source  = "github.com/hashicorp/googlecompute"
    }
  }
}

variable "project_id" {
  type    = string
  default = "gpu-course-mercadoalex-26"
}

variable "zone" {
  type    = string
  default = "us-central1-a"
}

variable "driver_branch" {
  type        = string
  default     = "595"
  description = "NVIDIA server driver branch. 595 was tested on A100 on 2026-12-26."
}

variable "gpu_operator_version" {
  type        = string
  default     = ""
  description = "GPU Operator chart version, e.g. v25.3.0. Empty = newest at build time (written to /etc/gpu-course-image.txt)."
}

variable "k3s_channel" {
  type    = string
  default = "stable"
}

variable "with_vllm" {
  type        = bool
  default     = false
  description = "Also bake the vLLM image (about 10 GB). Only needed for VMs that serve LLMs."
}

variable "vllm_tag" {
  type        = string
  default     = "v0.36.0"
  description = "vLLM image tag to bake when with_vllm is true. Must match course-1/manifests/vllm-qwen2-7b*.yaml."
}

variable "with_model" {
  type        = bool
  default     = false
  description = "Also bake Qwen2-7B-Instruct (about 15.2 GB) into /opt/models, for the offline restricted mode. Costs about 15 GB more in the image. If false, the VM downloads it at first boot (restricted mode only)."
}

source "googlecompute" "gpu" {
  project_id              = var.project_id
  zone                    = var.zone
  source_image_family     = "ubuntu-2204-lts"
  source_image_project_id = ["ubuntu-os-cloud"]
  machine_type            = "e2-standard-4"
  disk_size               = 100
  disk_type               = "pd-balanced"
  subnetwork              = "gpu-students-us-central1"
  use_iap                 = true
  ssh_username            = "packer"
  image_name              = "gpu-course-vm-{{timestamp}}"
  image_family            = "gpu-course-vm"
  image_description       = "GPU course VM: NVIDIA ${var.driver_branch} driver, container toolkit, Tailscale, k3s, GPU Operator images"
  image_labels = {
    course = "gpu-k8s"
  }
  labels = {
    course = "gpu-k8s"
    role   = "image-builder"
  }
}

build {
  sources = ["source.googlecompute.gpu"]

  provisioner "file" {
    source      = "../terraform/gpu-student-vm/fetch-model.sh"
    destination = "/tmp/fetch-model.sh"
  }

  provisioner "shell" {
    script          = "provision.sh"
    execute_command = "sudo -E bash '{{ .Path }}'"
    environment_vars = [
      "DRIVER_BRANCH=${var.driver_branch}",
      "GPU_OPERATOR_VERSION=${var.gpu_operator_version}",
      "K3S_CHANNEL=${var.k3s_channel}",
      "WITH_VLLM=${var.with_vllm}",
      "VLLM_TAG=${var.vllm_tag}",
      "WITH_MODEL=${var.with_model}",
    ]
  }
}
