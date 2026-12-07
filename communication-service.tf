locals {
  communication_services = var.communication_services != null ? var.communication_services : {}

  communication_service_names = {
    for k, v in local.communication_services :
    k => v.name != null ? v.name : lower("${local.project_short_name}-${k}-${var.environment}-comm-service")
  }

  # Filtered on caller-provided keys only
  communication_services_with_key_vault = {
    for k, v in local.communication_services : k => v if v.key_vault_key != null || v.key_vault_id != null
  }
}

# Communication Services are global resources: data_location sets where data is stored at rest
resource "azurerm_communication_service" "this" {
  for_each = local.communication_services

  name                = local.communication_service_names[each.key]
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  data_location       = each.value.data_location

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_key_vault_secret" "communication_service_connection_string" {
  for_each = local.communication_services_with_key_vault

  name         = "${local.communication_service_names[each.key]}-connection-string"
  value        = azurerm_communication_service.this[each.key].primary_connection_string
  content_type = "connection-string"
  key_vault_id = each.value.key_vault_key != null ? local.key_vault_ids[each.value.key_vault_key] : each.value.key_vault_id

  tags = local.common_tags

  # Data-plane writes and deletes need RBAC on the vault; keep the role
  # assignments alive until the secrets are gone on destroy.
  depends_on = [
    azurerm_role_assignment.key_vault,
    azurerm_role_assignment.key_vault_provider_access,
  ]
}
