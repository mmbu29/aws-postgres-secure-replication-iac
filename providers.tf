# Automated Deployment of a Security-Hardened PostgreSQL 15 High-Availability Cluster on AWS RHEL 9 using Infrastructure as Code

# --- TERRAFORM SETTINGS ---
# This block configures the behavior of Terraform itself
terraform {
  # Enforces a specific Terraform CLI version to prevent breaking changes 
  # "~> 1.11.0" allows patch updates (1.11.1) but prevents minor upgrades (1.12.0)
  required_version = "~> 1.11.0"

  # Declares the external plugins (providers) required to manage resources
  required_providers {
    # The AWS provider allows Terraform to interact with Amazon Web Services
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0" # Allows any version in the 5.x range
    }
    # The HTTP provider is used to fetch data from web endpoints (e.g., your public IP)
    http = {
      source  = "hashicorp/http"
      version = "~> 3.0"
    }
  }
}

# --- PROVIDER CONFIGURATION ---
# Defines the specific connection settings for the AWS account
provider "aws" {
  region  = "us-east-1" # The AWS region where resources will be deployed
  profile = "mmbu29"    # Refers to a specific named profile in your ~/.aws/credentials file
}

# --- REMOTE BACKEND ---
# Moves the 'terraform.tfstate' file from your local computer to a shared S3 bucket
# This is critical for team collaboration and preventing state corruption

# --- REMOTE BACKEND ---
terraform {
  backend "s3" {
    bucket       = "rmax-terraform-state-kinesis-project" # The bucket you just created
    key          = "postgres/terraform.tfstate"
    region       = "us-east-1"
    profile      = "mmbu29"
    encrypt      = true # Required: Encrypts the state file
    use_lockfile = true # Recommended: Enables native S3 state locking
  }
}

