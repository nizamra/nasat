locals {
  opsdecoded_accounts = {
    api       = "opsdecoded_runtime"
    worker    = "opsdecoded_worker"
    renderer  = "opsdecoded_renderer"
    publisher = "opsdecoded_publisher"
    migration = "opsdecoded_owner"
  }

  # Only key names are public resource identifiers. Values remain sensitive.
  opsdecoded_keys = merge([
    for scope in keys(local.opsdecoded_accounts) : {
      for name in setunion(["DATABASE_USER"], nonsensitive(keys(var.opsdecoded_secrets[scope]))) :
      "${scope}/${name}" => { scope = scope, name = name }
    }
  ]...)
}

resource "infisical_project" "opsdecoded" {
  for_each = local.opsdecoded_accounts
  name     = "OpsDecoded ${each.key}"
  slug     = "opsdecoded-${each.key}"
  lifecycle { prevent_destroy = true }
}

resource "infisical_secret" "opsdecoded" {
  for_each     = local.opsdecoded_keys
  workspace_id = infisical_project.opsdecoded[each.value.scope].id
  env_slug     = "prod"
  folder_path  = "/"
  name         = each.value.name
  value        = each.value.name == "DATABASE_USER" ? local.opsdecoded_accounts[each.value.scope] : var.opsdecoded_secrets[each.value.scope][each.value.name]
}

resource "infisical_identity" "opsdecoded" {
  for_each = local.opsdecoded_accounts
  org_id   = var.organization_id
  name     = "opsdecoded-${each.key}-operator"
  role     = "member"
}

resource "infisical_identity_kubernetes_auth" "opsdecoded" {
  for_each                      = local.opsdecoded_accounts
  identity_id                   = infisical_identity.opsdecoded[each.key].id
  kubernetes_host               = var.k8s_api_host
  kubernetes_ca_certificate     = var.k8s_ca_certificate
  token_reviewer_jwt            = var.token_reviewer_jwt
  token_reviewer_mode           = "api"
  allowed_namespaces            = ["opsdecoded"]
  allowed_service_account_names = ["${each.key}-reader"]
}

resource "infisical_project_identity" "opsdecoded" {
  for_each    = local.opsdecoded_accounts
  project_id  = infisical_project.opsdecoded[each.key].id
  identity_id = infisical_identity.opsdecoded[each.key].id
  roles       = [{ role_slug = "viewer" }]
}

resource "kubernetes_secret_v1" "opsdecoded" {
  for_each = local.opsdecoded_accounts
  metadata {
    name      = "${each.key}-identity"
    namespace = "opsdecoded"
  }
  data = { identityId = infisical_identity.opsdecoded[each.key].id }
}
