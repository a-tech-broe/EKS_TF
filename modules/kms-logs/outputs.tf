output "key_arn" {
  description = "ARN of the CloudWatch Logs KMS key."
  value       = aws_kms_key.this.arn
}
