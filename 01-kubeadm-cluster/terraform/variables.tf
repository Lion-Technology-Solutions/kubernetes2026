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
  description = "Your public IP in CIDR form (for example 203.0.113.10/32). Only this address can reach SSH and the API server (and NodePorts, unless nodeport_cidr is set). startup.sh fills it in for you."
  type        = string

  validation {
    condition     = can(cidrhost(var.allowed_cidr, 0))
    error_message = "allowed_cidr must be a valid CIDR such as 203.0.113.10/32."
  }
}

variable "nodeport_cidr" {
  description = "Who may open apps published with NodePort Services (TCP 30000-32767) on the nodes' public IPs. Empty means the same as allowed_cidr (only you). Use 0.0.0.0/0 to let anyone, for example the whole class, open the app. startup.sh -o sets this."
  type        = string
  default     = ""

  validation {
    condition     = var.nodeport_cidr == "" || can(cidrhost(var.nodeport_cidr, 0))
    error_message = "nodeport_cidr must be empty or a valid CIDR such as 0.0.0.0/0 or 203.0.113.0/24."
  }
}

variable "app_node_port" {
  description = "NodePort of the LionTech Health frontend Service (02-pods-services/templates/20-services.yaml). Used to print the app's addresses."
  type        = number
  default     = 30080

  validation {
    condition     = var.app_node_port >= 30000 && var.app_node_port <= 32767
    error_message = "A NodePort must be between 30000 and 32767."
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
