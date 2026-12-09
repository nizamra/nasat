# --- n8n ---
resource "infisical_project" "n8n" {
  name = "n8n"
  slug = "n8n-homelab"
}

resource "infisical_secret" "n8n" {
  for_each = toset([
    "N8N_ENCRYPTION_KEY",
    "N8N_WEBHOOK_URL",
  ])
  name         = each.key
  value        = var.n8n_secrets[each.key]
  env_slug     = "staging"
  workspace_id = infisical_project.n8n.id
  folder_path  = "/"
}

resource "infisical_identity" "n8n" {
  name   = "n8n-operator"
  role   = "member"
  org_id = var.organization_id
}

resource "infisical_identity_kubernetes_auth" "n8n" {
  identity_id                   = infisical_identity.n8n.id
  kubernetes_host               = var.k8s_api_host
  kubernetes_ca_certificate     = var.k8s_ca_certificate
  token_reviewer_jwt            = var.token_reviewer_jwt
  allowed_namespaces            = ["n8n"]
  allowed_service_account_names = ["n8n-infisical-reader"]
  token_reviewer_mode           = "api"
}

resource "infisical_project_identity" "n8n" {
  project_id  = infisical_project.n8n.id
  identity_id = infisical_identity.n8n.id
  roles = [
    { role_slug = "viewer" }
  ]
}

resource "kubernetes_secret_v1" "n8n_identity" {
  metadata {
    name      = "n8n-infisical-identity"
    namespace = "n8n"
  }
  data = {
    identityId = infisical_identity.n8n.id
  }
}
