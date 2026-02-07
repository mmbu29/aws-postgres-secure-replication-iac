pg-stream-iac
Secure, Standalone PostgreSQL 15 High-Availability Cluster
A production-ready Infrastructure as Code (IaC) deployment of a PostgreSQL streaming replication cluster on AWS RHEL 9, fully automated via GitHub Actions.
Architecture Overview
This project provisions a self-healing database cluster designed for high availability and data resilience.

Primary Node: Handles read/write traffic and serves as the WAL (Write-Ahead Log) source.

Standby Node: A "Hot Standby" that clones data via pg_basebackup and streams updates in real-time.

Infrastructure: AWS EC2 (RHEL 9), VPC-native networking, and S3-managed remote state.

CI/CD: GitHub Actions using OIDC (OpenID Connect) for secure, keyless AWS authentication.
Technical Challenges & Solutions
The Problem: Moving from a local terraform.tfstate to a remote S3 backend caused 403 Forbidden errors. Terraform attempted to inspect a bucket that either didn't exist yet or lacked the necessary IAM permissions to "Head" the object.

The Solution: I performed a manual "bootstrap" of the S3 bucket using the AWS CLI (enabling versioning and encryption), followed by a terraform init -reconfigure. This forced Terraform to ignore the corrupted local cache and successfully migrate the infrastructure "memory" to the cloud.

2. Security Hardening vs. Operational Necessity
The Problem: tfsec audits flagged outbound traffic (0.0.0.0/0) as a high risk. However, the RHEL nodes required egress access to reach the PostgreSQL Global Development Group (PGDG) repositories for package installation.

The Solution: I implemented a defense-in-depth strategy:

IMDSv2 Enforcement: Required session tokens for metadata access to prevent SSRF.

EBS Encryption: Enabled AES-256 at-rest encryption for all database volumes.

Selective Suppression: I used # tfsec:ignore for the egress rule, documented specifically for DNF/YUM package management, balancing security with functional automation.

3. Orchestrating the Standby Node Bootstrap
The Problem: The Standby node often failed its initial setup because it attempted to run pg_basebackup before the Primary Master had completed its initdb and service startup.

The Solution: I authored a specialized bash "wait" loop within the user_data script to ensure the Standby remains patient:

until (echo > /dev/tcp/${aws_instance.primary_master.private_ip}/5432) >/dev/null 2>&1; do 
  echo "Waiting for Primary Master..."
  sleep 5
done
This ensures a successful data handshake only when the Primary is ready to accept the replication stream.
Prerequisites
AWS CLI configured with a profile (e.g., mmbu29).

A pre-existing S3 bucket for Terraform state.

An AWS Key Pair (e.g., jenna) created in us-east-1.
Deployment
Clone the Repo:

Bash
git clone https://github.com/your-username/pg-stream-iac.git
cd pg-stream-iac
Initialize Backend:

Bash
terraform init -reconfigure
Deploy via CLI:

Bash
terraform apply -var="key_name=jenna" -auto-approve
Security Features
Dynamic Firewalls: Security groups automatically fetch the developer's public IP using icanhazip.com.

Isolated Replication: Port 5432 is only open internally between the Primary and Standby private IPs.

Zero-Key CI/CD: Uses GitHub OIDC to assume AWS IAM roles without storing long-lived secrets.
Verification & Smoke Test Guide
After the GitHub Action completes, follow these steps to prove that your Primary and Standby nodes are communicating and that data is flowing correctly.

1. Access the Instances
Use your private key (e.g., jenna.pem) and the public IPs provided in the Terraform outputs.

Bash
# Connect to Primary Master
ssh -i jenna.pem ec2-user@<MASTER_PUBLIC_IP>

# Connect to Standby Slave
ssh -i jenna.pem ec2-user@<SLAVE_PUBLIC_IP>
2. Check Replication Status (Run on Primary)
Log in to the Primary Master and check the pg_stat_replication view. This will show you the connected Standby and the real-time "write" and "replay" lag.

SQL
-- Switch to the postgres user and enter psql
sudo -u postgres psql

-- Run this query to see connected standbys
SELECT 
    application_name, 
    client_addr, 
    state, 
    sync_state, 
    (pg_current_wal_lsn() - replay_lsn) AS lag_bytes 
FROM pg_stat_replication;
Expected Result: state should be streaming and sync_state should be async (the default for our setup).

3. Verify Standby Mode (Run on Standby)
Log in to the Standby Slave and verify it is running in recovery mode (read-only).

SQL
sudo -u postgres psql -c "SELECT pg_is_in_recovery();"
Expected Result: t (True). This confirms the node is a "Follower."

4. The Smoke Test: Data Flow Verification
Perform a "write" on the Master and watch it appear on the Slave.

Step A: Create a table and insert data on the Primary Master:

SQL
-- On MASTER
CREATE TABLE replication_test (id serial PRIMARY KEY, message text, created_at timestamp default now());
INSERT INTO replication_test (message) VALUES ('Hello from the Primary Node!');
Step B: Query the table on the Standby Slave:

SQL
-- On SLAVE
SELECT * FROM replication_test;
Success: If you see the "Hello from the Primary Node!" row, your streaming replication is officially functional!

5. Security Check: Metadata Protection
Ensure that IMDSv2 is working by attempting to curl the metadata service without a token.

Bash
# Run on either node
curl http://169.254.169.254/latest/meta-data/

