# Input Variables
# https://opentofu.org/docs/language/values/variables

variable "image_digest" {
  description = "Immutable digest of the podcertificate-controller-setup image, published by .github/workflows/podcertificate-controller-setup-image.yml"
  type        = string

  validation {
    condition     = can(regex("^sha256:[0-9a-f]{64}$", var.image_digest))
    error_message = "The image digest must be a sha256 digest."
  }
}
