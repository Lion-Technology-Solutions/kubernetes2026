terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.60"
    }
    http = {
      source  = "hashicorp/http"
      version = ">= 3.4"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "liontech-kubernetes-2026"
      Lesson    = "04-services-networking"
      Owner     = var.student_name
      ManagedBy = "terraform"
    }
  }
}
