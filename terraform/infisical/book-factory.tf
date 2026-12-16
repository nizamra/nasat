resource "infisical_project" "book_factory" {
  name = "Book Factory"
  slug = "book-factory"

  # The controller seeds application keys into this project without Terraform state.
  lifecycle { prevent_destroy = true }
}

resource "random_password" "book_factory_postgres" {
  length  = 40
  special = false
  lifecycle { prevent_destroy = true }
}

resource "infisical_secret" "book_factory_postgres" {
  name         = "POSTGRES_PASSWORD"
  value        = random_password.book_factory_postgres.result
  env_slug     = "prod"
  workspace_id = infisical_project.book_factory.id
  folder_path  = "/"
}

# Preserve any existing legacy key without requiring its value as an input.
removed {
  from = infisical_secret.book_factory

  lifecycle {
    destroy = false
  }
}

output "book_factory_postgres_password" {
  description = "Generated credential consumed by Nasat's PostgreSQL bootstrap automation."
  value       = random_password.book_factory_postgres.result
  sensitive   = true
}

resource "infisical_identity" "book_factory" {
  name   = "book-factory-operator"
  role   = "member"
  org_id = var.organization_id
}

resource "infisical_identity_kubernetes_auth" "book_factory" {
  identity_id                   = infisical_identity.book_factory.id
  kubernetes_host               = var.k8s_api_host
  kubernetes_ca_certificate     = var.k8s_ca_certificate
  token_reviewer_jwt            = var.token_reviewer_jwt
  allowed_namespaces            = ["book-factory"]
  allowed_service_account_names = ["book-factory-infisical-reader"]
  token_reviewer_mode           = "api"
}

resource "infisical_project_identity" "book_factory" {
  project_id  = infisical_project.book_factory.id
  identity_id = infisical_identity.book_factory.id
  roles = [
    { role_slug = "viewer" }
  ]
}

resource "kubernetes_secret_v1" "book_factory_identity" {
  metadata {
    name      = "book-factory-infisical-identity"
    namespace = "book-factory"
  }
  data = {
    identityId = infisical_identity.book_factory.id
  }
}
