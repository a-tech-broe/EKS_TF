locals {
  tags = {
    Project     = var.project
    Environment = var.environment
    Layer       = "platform"
    ManagedBy   = "terraform"
  }
}
