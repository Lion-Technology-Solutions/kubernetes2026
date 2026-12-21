variable "region" {
  description = "AWS region for the EKS cluster."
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
  description = "Your public IP in CIDR form (203.0.113.10/32). Only this address can reach the Kubernetes API. deploy.sh fills it in."
  type        = string

  validation {
    condition     = can(cidrhost(var.allowed_cidr, 0))
    error_message = "allowed_cidr must be a valid CIDR such as 203.0.113.10/32."
  }
}

variable "kubernetes_version" {
  description = "EKS Kubernetes version, for example \"1.34\". Empty = the newest version EKS offers today."
  type        = string
  default     = ""
}

variable "vpc_cidr" {
  description = "Address range of the lesson VPC."
  type        = string
  default     = "10.40.0.0/16"
}

variable "node_instance_type" {
  description = "EC2 type for the worker nodes."
  type        = string
  default     = "t3.medium"
}

variable "node_count" {
  description = "How many worker nodes (EC2 instances) to run. They are the targets of the load balancer."
  type        = number
  default     = 2

  validation {
    condition     = var.node_count >= 1 && var.node_count <= 4
    error_message = "Use 1 to 4 nodes."
  }
}

variable "lb_controller_version" {
  description = "AWS Load Balancer Controller version. Its IAM policy is downloaded for this exact version; deploy.sh installs the matching Helm chart."
  type        = string
  default     = "v2.11.0"
}
