locals {
  key_vaults = var.key_vaults != null ? var.key_vaults : {}

  # Key vault ID per key; other resources store secrets with `key_vault_key` (or `key_vault_id` for an existing vault)
  key_vault_ids   = { for k, v in azurerm_key_vault.this : k => v.id }
  key_vault_names = { for k, v in azurerm_key_vault.this : k => v.name }

  # Friendly names for Microsoft first-party service principals, mapped to their
  # application (client) IDs. Client IDs are the same in every tenant, object IDs are not.
  key_vault_provider_aliases = {
    "Microsoft Azure App Service"             = "abfa0a7c-a6b6-4736-8310-5855508787cd"
    "Microsoft Azure WebSites"                = "abfa0a7c-a6b6-4736-8310-5855508787cd"
    "Microsoft.Azure.CertificateRegistration" = "f3c21649-0979-4721-ac85-b0216b2cf413"
    "Microsoft.AzureFrontDoor-Cdn"            = "205478c0-bd83-4e1b-a9d6-db63a3e1e1c8"
  }

  key_vault_provider_access = merge([
    for kv_key, kv in local.key_vaults : {
      for provider in coalesce(kv.provider_access, []) :
      "${kv_key}/${provider}" => {
        kv_key    = kv_key
        client_id = lookup(local.key_vault_provider_aliases, provider, can(regex(local.guid_regex, provider)) ? provider : null)
        name      = lookup(local.key_vault_provider_aliases, provider, null) == null && !can(regex(local.guid_regex, provider)) ? provider : null
      }
    }
  ]...)

  key_vault_secrets = merge([
    for kv_key, kv in local.key_vaults : {
      for secret_key, secret in coalesce(kv.random_secrets, {}) :
      "${kv_key}/${secret_key}" => {
        kv_key     = kv_key
        secret_key = secret_key
        config     = secret
      }
    }
  ]...)

  key_vault_role_assignments = merge([
    for kv_key, kv in local.key_vaults : merge([
      for kind in ["users", "groups", "service_principals"] : merge([
        for principal, roles in coalesce(try(kv.iam[kind], null), {}) : {
          for role in toset(roles) :
          "${kv_key}/${kind}/${principal}/${role}" => {
            kv_key    = kv_key
            kind      = kind
            principal = principal
            role      = role
          }
        }
      ]...)
    ]...)
  ]...)
}

resource "azurerm_key_vault" "this" {
  for_each = local.key_vaults

  name                          = each.value.name != null ? each.value.name : substr(lower(replace("${local.project_short_name}-${each.key}-kv-${var.environment}-${local.location_abbreviation}", "_", "-")), 0, 24)
  resource_group_name           = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location                      = coalesce(each.value.location, azurerm_resource_group.this.location)
  tenant_id                     = data.azurerm_client_config.current.tenant_id
  sku_name                      = each.value.sku_name
  public_network_access_enabled = each.value.public_network_access_enabled
  rbac_authorization_enabled    = true
  soft_delete_retention_days    = each.value.soft_delete_retention_days
  purge_protection_enabled      = each.value.purge_protection_enabled

  network_acls {
    bypass         = each.value.network_bypass
    default_action = each.value.network_default_action
    ip_rules       = coalesce(each.value.ip_rules, [])
    # Subnets need the Microsoft.KeyVault service endpoint
    virtual_network_subnet_ids = concat(
      coalesce(each.value.subnet_ids, []),
      [for k in coalesce(each.value.subnet_keys, []) : local.subnet_ids[k]]
    )
  }

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "random_password" "kv_secrets" {
  for_each = local.key_vault_secrets

  length           = each.value.config.length
  lower            = each.value.config.lower
  upper            = each.value.config.upper
  numeric          = each.value.config.numeric
  special          = each.value.config.special
  min_lower        = each.value.config.min_lower
  min_upper        = each.value.config.min_upper
  min_numeric      = each.value.config.min_numeric
  min_special      = each.value.config.min_special
  override_special = each.value.config.override_special
}

resource "azurerm_key_vault_secret" "random" {
  for_each = local.key_vault_secrets

  name         = each.value.secret_key
  value        = random_password.kv_secrets[each.key].result
  key_vault_id = azurerm_key_vault.this[each.value.kv_key].id

  tags = local.common_tags

  # Data-plane writes and deletes need RBAC on the vault; keep the role
  # assignments alive until the secrets are gone on destroy.
  depends_on = [
    azurerm_role_assignment.key_vault,
    azurerm_role_assignment.key_vault_provider_access,
  ]
}

# Microsoft first-party service principals, looked up by client ID (or display name) per tenant
data "azuread_service_principal" "key_vault_provider_access" {
  for_each = local.key_vault_provider_access

  client_id    = each.value.client_id
  display_name = each.value.name
}

resource "azurerm_role_assignment" "key_vault_provider_access" {
  for_each = local.key_vault_provider_access

  scope                = azurerm_key_vault.this[each.value.kv_key].id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azuread_service_principal.key_vault_provider_access[each.key].object_id
}

resource "azurerm_role_assignment" "key_vault" {
  for_each = local.key_vault_role_assignments

  scope                = azurerm_key_vault.this[each.value.kv_key].id
  role_definition_name = each.value.role
  principal_id         = local.principal_object_ids["${each.value.kind}/${each.value.principal}"]
}
