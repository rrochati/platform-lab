terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = ">= 2.36"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.0"
    }
  }

  # Shared settings in ../backend.hcl:
  #   terraform init -backend-config=../backend.hcl
  backend "s3" {
    key = "platform/terraform.tfstate"
  }
}
