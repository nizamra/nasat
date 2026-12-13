# All values below are written to terraform.tfvars by ansible-k3s/playbooks/10-infisical-bootstrap.yaml.
variable "infisical_host" {
  type        = string
  description = "URL of the Infisical instance as reachable from this PC."
  default     = "http://infisical.nasat.local"
}

variable "kubeconfig_path" {
  type        = string
  description = "Kubeconfig used by the kubernetes provider."
  default     = "~/.kube/config"
}

variable "k8s_api_host" {
  type        = string
  description = "API server address as Infisical (running inside the cluster) reaches it, for TokenReview."
  default     = "https://kubernetes.default.svc"
}

variable "k8s_ca_certificate" {
  type      = string
  sensitive = false
}

variable "token_reviewer_jwt" {
  type      = string
  sensitive = true
}

variable "organization_id" {
  type = string
}

variable "monitoring_secrets" {
  description = "Secrets to publish in the Monitoring project prod environment. Values are stored in Terraform state."
  type        = map(string)
  sensitive   = true
}

variable "n8n_secrets" {
  description = "Secrets to publish in the n8n project staging environment. Values are stored in Terraform state."
  type        = map(string)
  sensitive   = true
}

variable "book_factory_secret" {
  description = "Value for book-factory-secrets in Book Factory prod. Terraform state contains this value."
  type        = string
  sensitive   = true
  nullable    = false

  validation {
    condition     = length(trimspace(var.book_factory_secret)) > 0
    error_message = "The Book Factory secret must be a nonempty string."
  }
}
