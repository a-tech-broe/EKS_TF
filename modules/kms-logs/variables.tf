variable "name" {
  description = "Name used for the KMS alias (alias/<name>-logs)."
  type        = string
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
  default     = {}
}
