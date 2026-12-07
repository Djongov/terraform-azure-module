locals {
  container_registries = var.container_registries != null ? var.container_registries : {}

  container_registry_names = {
    # 5-50 alphanumeric characters, globally unique
    for k, v in local.container_registries :
    k => v.name != null ? v.name : substr(lower(replace("${local.project_short_name}${k}acr${local.location_abbreviation}", "/[^a-zA-Z0-9]/", "")), 0, 50)
  }

  # Registry ID per key; other resources reference a registry with `container_registry_key`
  container_registry_ids = { for k, v in azurerm_container_registry.this : k => v.id }

  container_registries_encrypted = { for k, v in local.container_registries : k => v if v.encryption != null }

  # Registries whose CMK key is created by the module (no existing key_vault_key_id)
  container_registry_encryption_keys = {
    for k, v in local.container_registries_encrypted : k => v if v.encryption.key_vault_key_id == null
  }

  # Registries where the module grants the encryption identity access to the key
  container_registry_encryption_access = {
    for k, v in local.container_registries_encrypted : k => v
    if v.encryption.key_vault_key != null || v.encryption.key_vault_id != null
  }

  container_registry_identity = {
    for k, v in local.container_registries : k => {
      type = (
        v.identity == null ? "UserAssigned" :
        v.encryption != null && v.identity.type == "SystemAssigned" ? "SystemAssigned, UserAssigned" :
        v.identity.type
      )
      encrypted    = v.encryption != null
      identity_ids = v.identity != null ? v.identity.identity_ids : []
    } if v.identity != null || v.encryption != null
  }

  container_registry_github_oidc = merge([
    for acr_key, acr in local.container_registries : {
      for gh_key, gh in coalesce(acr.github_oidc, {}) :
      "${acr_key}/${gh_key}" => merge(gh, {
        acr_key = acr_key
        gh_key  = gh_key
        subject = (
          gh.subject != null ? gh.subject :
          gh.environment != null ? "repo:${gh.organization}/${gh.repository}:environment:${gh.environment}" :
          "repo:${gh.organization}/${gh.repository}:ref:refs/heads/${gh.branch}"
        )
      })
    }
  ]...)

  container_registry_github_oidc_roles = merge([
    for k, gh in local.container_registry_github_oidc : {
      for role in toset(gh.roles) : "${k}/${role}" => { oidc_key = k, acr_key = gh.acr_key, role = role }
    }
  ]...)

  container_registry_role_assignments = merge([
    for acr_key, acr in local.container_registries : merge([
      for kind in ["users", "groups", "service_principals"] : merge([
        for principal, roles in coalesce(try(acr.iam[kind], null), {}) : {
          for role in toset(roles) :
          "${acr_key}/${kind}/${principal}/${role}" => {
            acr_key   = acr_key
            kind      = kind
            principal = principal
            role      = role
          }
        }
      ]...)
    ]...)
  ]...)

  container_registry_diagnostic_settings = merge([
    for acr_key, acr in local.container_registries : {
      for diag_key, diag in coalesce(acr.diagnostic_settings, {}) :
      "${acr_key}/${diag_key}" => merge(diag, { acr_key = acr_key, diag_key = diag_key })
      if diag.log_analytics_workspace_key != null || diag.log_analytics_workspace_id != null || diag.storage_account_id != null || diag.eventhub_authorization_rule_id != null
    }
  ]...)
}

# Identity the registry uses to reach its customer-managed key
resource "azurerm_user_assigned_identity" "container_registry_encryption" {
  for_each = local.container_registries_encrypted

  name                = lower("${local.project_short_name}-${each.key}-acr-uai-key-vault-encryption-${local.location_abbreviation}")
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location            = coalesce(each.value.location, azurerm_resource_group.this.location)

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_key_vault_key" "container_registry_encryption" {
  for_each = local.container_registry_encryption_keys

  name         = each.value.encryption.key_name != null ? each.value.encryption.key_name : "${local.container_registry_names[each.key]}-cmk"
  key_vault_id = each.value.encryption.key_vault_key != null ? local.key_vault_ids[each.value.encryption.key_vault_key] : each.value.encryption.key_vault_id
  key_type     = "RSA"
  key_size     = each.value.encryption.key_size
  key_opts     = ["unwrapKey", "wrapKey"]

  tags = local.common_tags

  # The identity running Terraform needs key permissions (e.g. Key Vault Crypto Officer) on module vaults
  depends_on = [azurerm_role_assignment.key_vault]
}

resource "azurerm_role_assignment" "container_registry_encryption" {
  for_each = local.container_registry_encryption_access

  scope = (
    each.value.encryption.key_vault_key_id == null
    ? azurerm_key_vault_key.container_registry_encryption[each.key].resource_versionless_id
    : (each.value.encryption.key_vault_key != null ? local.key_vault_ids[each.value.encryption.key_vault_key] : each.value.encryption.key_vault_id)
  )
  role_definition_name = "Key Vault Crypto Service Encryption User"
  principal_id         = azurerm_user_assigned_identity.container_registry_encryption[each.key].principal_id
}

resource "azurerm_container_registry" "this" {
  for_each = local.container_registries

  name                          = local.container_registry_names[each.key]
  resource_group_name           = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location                      = coalesce(each.value.location, azurerm_resource_group.this.location)
  sku                           = each.value.sku
  admin_enabled                 = each.value.admin_enabled
  public_network_access_enabled = each.value.public_network_access_enabled
  quarantine_policy_enabled     = each.value.quarantine_policy_enabled
  retention_policy_in_days      = each.value.sku == "Premium" ? coalesce(each.value.retention_policy_in_days, 7) : null
  zone_redundancy_enabled       = each.value.zone_redundancy_enabled
  network_rule_bypass_option    = each.value.network_rule_bypass_option

  dynamic "georeplications" {
    for_each = coalesce(each.value.georeplications, [])

    content {
      location                        = georeplications.value.location
      zone_redundancy_enabled         = georeplications.value.zone_redundancy_enabled
      global_endpoint_routing_enabled = georeplications.value.global_endpoint_routing_enabled
      tags                            = merge(local.common_tags, coalesce(georeplications.value.tags, {}))
    }
  }

  encryption = each.value.encryption != null ? [{
    key_vault_key_id   = each.value.encryption.key_vault_key_id != null ? each.value.encryption.key_vault_key_id : azurerm_key_vault_key.container_registry_encryption[each.key].versionless_id
    identity_client_id = azurerm_user_assigned_identity.container_registry_encryption[each.key].client_id
  }] : []

  dynamic "identity" {
    for_each = contains(keys(local.container_registry_identity), each.key) ? [local.container_registry_identity[each.key]] : []

    content {
      type = identity.value.type
      identity_ids = strcontains(identity.value.type, "UserAssigned") ? concat(
        identity.value.identity_ids,
        identity.value.encrypted ? [azurerm_user_assigned_identity.container_registry_encryption[each.key].id] : []
      ) : null
    }
  }

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )

  # The identity must be able to use the key before the registry is created with it
  depends_on = [azurerm_role_assignment.container_registry_encryption]
}

resource "azurerm_role_assignment" "container_registry" {
  for_each = local.container_registry_role_assignments

  scope                = azurerm_container_registry.this[each.value.acr_key].id
  role_definition_name = each.value.role
  principal_id         = local.principal_object_ids["${each.value.kind}/${each.value.principal}"]
}

# GitHub Actions OIDC identities (e.g. to push images from a workflow without stored credentials)
resource "azurerm_user_assigned_identity" "container_registry_github" {
  for_each = local.container_registry_github_oidc

  name                = each.value.name != null ? each.value.name : lower("github-acr-${each.value.acr_key}-${each.value.gh_key}")
  resource_group_name = coalesce(local.container_registries[each.value.acr_key].resource_group_name, azurerm_resource_group.this.name)
  location            = coalesce(local.container_registries[each.value.acr_key].location, azurerm_resource_group.this.location)

  tags = merge(
    local.common_tags,
    coalesce(local.container_registries[each.value.acr_key].tags, {}),
    {
      purpose = "GitHub OIDC for container registry ${each.value.acr_key}"
      repo    = "${each.value.organization}/${each.value.repository}"
    }
  )
}

resource "azurerm_federated_identity_credential" "container_registry_github" {
  for_each = local.container_registry_github_oidc

  name                      = "github-oidc-${each.value.gh_key}"
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = "https://token.actions.githubusercontent.com"
  user_assigned_identity_id = azurerm_user_assigned_identity.container_registry_github[each.key].id
  subject                   = each.value.subject
}

resource "azurerm_role_assignment" "container_registry_github" {
  for_each = local.container_registry_github_oidc_roles

  scope                = azurerm_container_registry.this[each.value.acr_key].id
  role_definition_name = each.value.role
  principal_id         = azurerm_user_assigned_identity.container_registry_github[each.value.oidc_key].principal_id
}

resource "azurerm_monitor_diagnostic_setting" "container_registry" {
  for_each = {
    for k, v in local.container_registry_diagnostic_settings : k => v
    if length([for cat, enabled in v.log_categories : cat if enabled == true && cat != "Audit"]) > 0
  }

  name               = each.value.name != null ? each.value.name : "${local.container_registry_names[each.value.acr_key]}-${each.value.diag_key}-diagnostic"
  target_resource_id = azurerm_container_registry.this[each.value.acr_key].id

  log_analytics_workspace_id     = each.value.log_analytics_workspace_key != null ? local.log_analytics_workspace_ids[each.value.log_analytics_workspace_key] : each.value.log_analytics_workspace_id
  storage_account_id             = each.value.storage_account_id
  eventhub_name                  = each.value.eventhub_namespace
  eventhub_authorization_rule_id = each.value.eventhub_authorization_rule_id

  dynamic "enabled_log" {
    for_each = { for cat, enabled in each.value.log_categories : cat => enabled if enabled == true && cat != "AllMetrics" && cat != "Audit" }
    content {
      category = enabled_log.key
    }
  }

  dynamic "enabled_metric" {
    for_each = try(each.value.log_categories.AllMetrics, false) == true ? ["AllMetrics"] : []
    content {
      category = enabled_metric.value
    }
  }
}

# Azure does not allow categories and category groups in the same diagnostic setting,
# so the "audit" category group gets its own setting.
resource "azurerm_monitor_diagnostic_setting" "container_registry_audit" {
  for_each = {
    for k, v in local.container_registry_diagnostic_settings : k => v
    if try(v.log_categories.Audit, false) == true
  }

  name               = each.value.name != null ? "${each.value.name}-audit" : "${local.container_registry_names[each.value.acr_key]}-${each.value.diag_key}-audit-diagnostic"
  target_resource_id = azurerm_container_registry.this[each.value.acr_key].id

  log_analytics_workspace_id     = each.value.log_analytics_workspace_key != null ? local.log_analytics_workspace_ids[each.value.log_analytics_workspace_key] : each.value.log_analytics_workspace_id
  storage_account_id             = each.value.storage_account_id
  eventhub_name                  = each.value.eventhub_namespace
  eventhub_authorization_rule_id = each.value.eventhub_authorization_rule_id

  enabled_log {
    category_group = "audit"
  }
}
