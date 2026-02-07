# --- DATA SOURCES: Fetching dynamic infrastructure details ---

# Fetches your current local public IP to dynamically restrict SSH access
data "http" "my_public_ip" { url = "https://ipv4.icanhazip.com" }

# Dynamically finds the latest official Red Hat Enterprise Linux (RHEL) 9 AMI ID
data "aws_ami" "rhel9" {
  most_recent = true
  owners      = ["309956199498"] # Official Red Hat owner ID
  filter {
    name   = "name"
    values = ["RHEL-9.*x86_64*"]
  }
}

# Retrieves metadata about your AWS account's default VPC
data "aws_vpc" "default" { default = true }

# Locates existing public subnets within your default VPC
data "aws_subnets" "public" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# --- SECURITY: Virtual Firewall Configuration ---

# Defines the Security Group (Firewall) for the database instances
resource "aws_security_group" "postgres_sg" {
  name        = "postgres-replication-sg"
  description = "Secure access for Postgres replication"
  vpc_id      = data.aws_vpc.default.id

  # Inbound: Restricts SSH access only to your specific public IP
  ingress {
    description = "SSH from developer"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["${chomp(data.http.my_public_ip.response_body)}/32"]
  }

  # Inbound: Allows internal PostgreSQL & Replication traffic between VPC nodes
  ingress {
    description = "Internal Replication"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = [data.aws_vpc.default.cidr_block]
  }

  # Outbound: Allows instances to fetch OS updates and PostgreSQL packages
  egress {
    description = "Allow all outbound traffic for OS updates and package downloads"
    from_port   = 0
    to_port     = 0
    protocol    = "-1" # Matches all protocols
    # tfsec:ignore:aws-ec2-no-public-egress-sgr (Acknowledging risk for DNF updates)
    cidr_blocks = ["0.0.0.0/0"]
  }
}



# --- BOOTSTRAP SCRIPTS: Automation Logic ---

locals {
  # PRIMARY MASTER: Installs PG15, creates replicator user, and opens WAL streaming
  primary_bootstrap = <<-EOT
    #!/bin/bash
    sudo dnf install -y https://download.postgresql.org/pub/repos/yum/reporpms/EL-9-x86_64/pgdg-redhat-repo-latest.noarch.rpm
    sudo dnf -qy module disable postgresql
    sudo dnf install -y postgresql15-server
    sudo /usr/pgsql-15/bin/postgresql-15-setup initdb
    sudo systemctl disable --now firewalld 
    echo "listen_addresses = '*'" | sudo tee -a /var/lib/pgsql/15/data/postgresql.conf
    echo "wal_level = replica" | sudo tee -a /var/lib/pgsql/15/data/postgresql.conf
    echo "host replication replicator 0.0.0.0/0 md5" | sudo tee -a /var/lib/pgsql/15/data/pg_hba.conf
    sudo systemctl enable --now postgresql-15
    sudo -u postgres psql -c "CREATE ROLE replicator WITH REPLICATION LOGIN PASSWORD 'pgadmin11';"
  EOT

  # STANDBY SLAVE: Clones data from Primary and starts in Read-Only standby mode
  standby_bootstrap = <<-EOT
    #!/bin/bash
    sudo dnf install -y https://download.postgresql.org/pub/repos/yum/reporpms/EL-9-x86_64/pgdg-redhat-repo-latest.noarch.rpm
    sudo dnf -qy module disable postgresql
    sudo dnf install -y postgresql15-server
    sudo systemctl stop postgresql-15
    sudo systemctl disable --now firewalld
    sudo rm -rf /var/lib/pgsql/15/data/*
    # Wait for Primary Master to be reachable on 5432 before cloning
    until (echo > /dev/tcp/${aws_instance.primary_master.private_ip}/5432) >/dev/null 2>&1; do sleep 5; done
    export PGPASSWORD='pgadmin11'
    sudo -u postgres pg_basebackup -h ${aws_instance.primary_master.private_ip} -D /var/lib/pgsql/15/data/ -U replicator -v -R -X stream
    sudo systemctl enable --now postgresql-15
  EOT
}

# --- COMPUTE: Provisioning the Instances ---

# Resource for the Primary (Writer) PostgreSQL Node
resource "aws_instance" "primary_master" {
  ami                    = data.aws_ami.rhel9.id
  instance_type          = var.instance_type
  key_name               = var.key_name
  subnet_id              = data.aws_subnets.public.ids[0] # Deploys in first public subnet
  vpc_security_group_ids = [aws_security_group.postgres_sg.id]

  # Security Hardening: Enforce IMDSv2 and Encrypt EBS Volume
  metadata_options { http_tokens = "required" }
  root_block_device { encrypted = true }

  user_data = local.primary_bootstrap
  tags      = { Name = "Primary_master" }
}

# Resource for the Standby (Read-Only) PostgreSQL Node
resource "aws_instance" "standby_slave" {
  ami                    = data.aws_ami.rhel9.id
  instance_type          = var.instance_type
  key_name               = var.key_name
  subnet_id              = data.aws_subnets.public.ids[1] # Deploys in second public subnet for redundancy
  vpc_security_group_ids = [aws_security_group.postgres_sg.id]

  # Security Hardening: Enforce IMDSv2 and Encrypt EBS Volume
  metadata_options { http_tokens = "required" }
  root_block_device { encrypted = true }

  user_data  = local.standby_bootstrap
  depends_on = [aws_instance.primary_master] # Ensures Primary is created first
  tags       = { Name = "Standby_slave" }
}
