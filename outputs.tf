# --- OUTPUT VALUES ---
# These outputs expose information from the root module, making it easy
# to connect to your instances once they are ready.

# The public IP of the Primary node for SSH and write operations
output "master_public_ip" {
  description = "The public IP address of the Primary Master node."
  value       = aws_instance.primary_master.public_ip
}

# The public IP of the Standby node for read-only queries
output "slave_public_ip" {
  description = "The public IP address of the Standby Slave node."
  value       = aws_instance.standby_slave.public_ip
}

# The internal IP used for the streaming replication connection
output "master_private_ip" {
  description = "The internal (private) IP address used for replication."
  value       = aws_instance.primary_master.private_ip
}
