output "control_plane_public_ip" {
  description = "Public IP of the control plane (API server on port 6443)."
  value       = aws_instance.control_plane.public_ip
}

output "worker_public_ips" {
  description = "Public IPs of the worker nodes."
  value       = aws_instance.worker[*].public_ip
}

output "ssh_control_plane" {
  description = "Command to SSH into the control plane."
  value       = "ssh -i ${abspath(local_sensitive_file.private_key.filename)} ubuntu@${aws_instance.control_plane.public_ip}"
}

output "inventory_file" {
  description = "Ansible inventory written by Terraform."
  value       = abspath(local_file.inventory.filename)
}

output "next_step" {
  description = "What to run next."
  value       = "cd ../ansible && ansible-playbook site.yml"
}
