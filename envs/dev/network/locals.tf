locals {
  name = "${var.project}-${var.environment}"

  tags = {
    Project     = var.project
    Environment = var.environment
    Layer       = "network"
    ManagedBy   = "terraform"
  }
}
