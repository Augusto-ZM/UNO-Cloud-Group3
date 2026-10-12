variable "region" {
  type    = string
  default = "us-east-1"
}

variable "project" {
  type    = string
  default = "vaultwarden"
}

variable "domain_name" {
  description = "Domain registered in Route 53, e.g. example.xyz"
  type        = string
}

variable "app_subdomain" {
  description = "Subdomain users visit, e.g. vault -> vault.example.xyz"
  type        = string
  default     = "vault"
}
