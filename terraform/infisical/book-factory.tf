resource "infisical_project" "book_factory" {
  name = "Book Factory"
  slug = "book-factory"
}

resource "infisical_secret" "book_factory" {
  name         = "book-factory-secrets"
  value        = var.book_factory_secret
  env_slug     = "prod"
  workspace_id = infisical_project.book_factory.id
  folder_path  = "/"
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
