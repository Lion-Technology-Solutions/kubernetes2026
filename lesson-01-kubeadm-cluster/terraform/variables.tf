variable "region" {
  description = "AWS region for the cluster."
  type        = string
  default     = "us-east-1"
}

variable "student_name" {
  description = "Your name or initials, used in resource names and tags (lowercase letters, digits and hyphens)."
  type        = string
  default     = "student"

  validation {
    condition     = can(regex("^[a-z0-9-]{2,20}$", var.student_name))
    error_message = "Use 2-20 lowercase letters, digits or hyphens."
  }
}

variable "allowed_cidr" {
  description = "Your public IP in CIDR form (for example 203.0.113.10/32). Only this address can reach SSH, the API server and NodePorts. scripts/up.sh fills it in for you."
  type        = string

  validation {
    condition     = can(cidrhost(var.allowed_cidr, 0))
    error_message = "allowed_cidr must be a valid CIDR such as 203.0.113.10/32."
  }
}

variable "control_plane_type" {
  description = "Instance type for the control plane (kubeadm needs at least 2 vCPUs and 2 GiB of memory)."
  type        = string
  default     = "t3.medium"
}

variable "worker_type" {
  description = "Instance type for each worker node."
  type        = string
  default     = "t3.medium"
}

variable "worker_count" {
  description = "Number of worker nodes."
  type        = number
  default     = 2

  validation {
    condition     = var.worker_count >= 1 && var.worker_count <= 5
    error_message = "Use between 1 and 5 workers."
  }
}

variable "disk_size_gb" {
  description = "Root disk size for every node."
  type        = number
  default     = 30
}

variable "vpc_cidr" {
  description = "CIDR block for the lab VPC. Must not overlap the Calico pod network (192.168.0.0/16)."
  type        = string
  default     = "10.240.0.0/16"
}
