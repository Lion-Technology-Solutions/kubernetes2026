output "cluster_name" {
  value = aws_eks_cluster.this.name
}

output "region" {
  value = var.region
}

output "vpc_id" {
  value = aws_vpc.this.id
}

output "kubernetes_version" {
  value = aws_eks_cluster.this.version
}

output "public_subnets" {
  value = { for s in aws_subnet.public : s.availability_zone => s.cidr_block }
}

output "lb_controller_chart_version" {
  description = "Helm chart version that matches lb_controller_version (chart 1.x.y = controller v2.x.y)."
  value       = replace(var.lb_controller_version, "/^v2\\./", "1.")
}
