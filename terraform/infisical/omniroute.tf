# --- OmniRoute ---
# Terraform creates the project, the read-only identity and the Kubernetes auth only.
# The secret VALUES (JWT_SECRET, API_KEY_SECRET, STORAGE_ENCRYPTION_KEY, INITIAL_PASSWORD)
# are entered in the Infisical UI (project "OmniRoute", environment "prod").
resource "infisical_project" "omniroute" {
  name = "OmniRoute"
  slug = "omniroute"
}

resource "infisical_identity" "omniroute" {
  name   = "omniroute-operator"
  role   = "member"
  org_id = var.organization_id
}

resource "infisical_identity_kubernetes_auth" "omniroute" {
  identity_id                   = infisical_identity.omniroute.id
  kubernetes_host               = var.k8s_api_host
  kubernetes_ca_certificate     = var.k8s_ca_certificate
  token_reviewer_jwt            = var.token_reviewer_jwt
  allowed_namespaces            = ["omniroute"]
  allowed_service_account_names = ["omniroute-infisical-reader"]
  token_reviewer_mode           = "api"
}

resource "infisical_project_identity" "omniroute" {
  project_id  = infisical_project.omniroute.id
  identity_id = infisical_identity.omniroute.id
  roles = [
    { role_slug = "viewer" }
  ]
}

# --- Kubernetes Secrets ---
resource "kubernetes_secret_v1" "omniroute_identity" {
  metadata {
    name      = "omniroute-infisical-identity"
    namespace = "omniroute"
  }
  data = {
    identityId = infisical_identity.omniroute.id
  }
}
