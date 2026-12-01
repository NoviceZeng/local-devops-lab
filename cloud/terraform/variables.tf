variable "api_key" {
  type      = string
  sensitive = true
}

variable "enable_acm" {
  description = "Enable ACM creation on emulators where certificate generation is supported."
  type        = bool
  default     = false
}
