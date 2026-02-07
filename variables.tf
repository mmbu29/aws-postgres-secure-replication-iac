# --- INPUT VARIABLES ---
# These variables allow the infrastructure to be customized without 
# modifying the core logic in main.tf.

# The name of your existing AWS Key Pair for SSH access
variable "key_name" {
  type        = string
  description = "The name of the AWS key pair (e.g., jenna) used for SSH access to the instances."
}

# The size of the virtual hardware for your database nodes
variable "instance_type" {
  type        = string
  description = "The EC2 instance type for the database nodes. t2.micro is recommended for free-tier testing."
  default     = "t2.micro"
}

# The geographic location for your infrastructure
variable "region" {
  type        = string
  description = "The AWS region where all resources (VPC, Instances, S3) will be deployed."
  default     = "us-east-1"
}
