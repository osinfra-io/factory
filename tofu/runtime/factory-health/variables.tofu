variable "image_version" {
  default     = "v0.4.4"
  description = "factory-health image tag"
  type        = string
}

variable "replicas" {
  default     = 1
  description = "Number of factory-health replicas"
  type        = number
}
