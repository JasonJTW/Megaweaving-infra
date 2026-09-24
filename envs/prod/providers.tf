terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {
    bucket       = "megaweaving-terraform-state-462457677414"
    key          = "prod/terraform.tfstate"
    region       = "ap-east-2"
    encrypt      = true
    profile      = "new"
    use_lockfile = true
  }
}

provider "aws" {
  region  = "ap-east-2"
  profile = "new"
}

provider "aws" {
  alias   = "us_east_1"
  region  = "us-east-1"
  profile = "new"
}
