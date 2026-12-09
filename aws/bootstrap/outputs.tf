output "state_bucket" {
  value = aws_s3_bucket.state.bucket
}

output "github_role_arns" {
  description = "Van en AWS_ROLE_ARN de los environments release-images, release-runtime y release-site de GitHub."
  value       = { for key, role in aws_iam_role.github : key => role.arn }
}

output "operator_role_arns" {
  description = "Perfiles locales: role_arn de cada perfil en ~/.aws/config (con mfa_serial o SSO)."
  value       = { for key, role in aws_iam_role.operator : key => role.arn }
}
