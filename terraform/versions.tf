terraform {
  required_version = ">= 1.10"

  required_providers {
    aws    = { source = "hashicorp/aws", version = "~> 6.0" }
    random = { source = "hashicorp/random", version = "~> 3.6" }
    tls    = { source = "hashicorp/tls", version = "~> 4.0" }
  }

  # Remote state in S3 with native lock file (Terraform >= 1.10).
  # The bucket is created once by terraform/bootstrap. Values: backend.hcl (not committed).
  #   terraform init -backend-config=backend.hcl
  backend "s3" {}
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = var.prefix
      Owner     = var.owner_tag
      Course    = "CSS4005"
      ManagedBy = "terraform"
      Theme     = var.theme
    }
  }
}

# Same account/region, no default_tags: for the few resources whose tagging API the
# Learner Lab denies (dlm:TagResource).
provider "aws" {
  alias  = "untagged"
  region = var.region
}
