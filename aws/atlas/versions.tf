terraform {
  required_version = "~> 1.14.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    mongodbatlas = {
      source  = "mongodb/mongodbatlas"
      version = "~> 2.0"
    }
  }
  backend "s3" {}
}

provider "aws" {
  region = var.region
  default_tags {
    tags = { Project = "en-corto", Stack = "atlas" }
  }
}

provider "mongodbatlas" {}

data "terraform_remote_state" "foundation" {
  backend = "s3"
  config = {
    bucket = var.state_bucket
    key    = var.foundation_key
    region = var.region
  }
}

locals {
  foundation = data.terraform_remote_state.foundation.outputs
  name       = local.foundation.runtime_config.name
}
