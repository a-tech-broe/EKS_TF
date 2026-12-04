locals {
  name = "${var.project}-${var.environment}"

  tags = {
    Project     = var.project
    Environment = var.environment
    Layer       = "runner"
    ManagedBy   = "terraform"
  }
}
