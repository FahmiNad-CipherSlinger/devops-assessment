output "instance_id" {
  description = "EC2 instance ID"
  value       = aws_instance.app.id
}

output "public_ip" {
  description = "Public IP of the instance (Elastic IP)"
  value       = aws_eip.app.public_ip
}

output "public_dns" {
  description = "Public DNS name"
  value       = aws_instance.app.public_dns
}

output "security_group_id" {
  description = "Security group ID"
  value       = aws_security_group.app.id
}

output "cloudwatch_log_group" {
  description = "CloudWatch Log Group name"
  value       = aws_cloudwatch_log_group.app.name
}

output "app_url" {
  description = "Application URL"
  value       = "http://${aws_eip.app.public_ip}:${var.app_port}"
}

output "github_actions_role_arn" {
  description = "OIDC role ARN for GitHub Actions deployment; null until github_oidc_provider_arn is configured"
  value       = try(aws_iam_role.github_actions[0].arn, null)
}
