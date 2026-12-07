locals {
  log_analytics_workspaces = var.log_analytics_workspaces != null ? var.log_analytics_workspaces : {}

  # Workspace ID per key; other resources reference a workspace with `log_analytics_workspace_key`
  log_analytics_workspace_ids = { for k, v in azurerm_log_analytics_workspace.this : k => v.id }

  log_analytics_role_assignments = merge([
    for ws_key, ws in local.log_analytics_workspaces : merge([
      for kind in ["users", "groups", "service_principals"] : merge([
        for principal, roles in coalesce(try(ws.iam[kind], null), {}) : {
          for role in toset(roles) :
          "${ws_key}/${kind}/${principal}/${role}" => {
            workspace = ws_key
            kind      = kind
            principal = principal
            role      = role
          }
        }
      ]...)
    ]...)
  ]...)
}

resource "azurerm_log_analytics_workspace" "this" {
  for_each = local.log_analytics_workspaces

  name                                    = each.value.name != null ? each.value.name : lower("${local.project_short_name}-${each.key}-la-${var.environment}-${local.location_abbreviation}")
  location                                = coalesce(each.value.location, azurerm_resource_group.this.location)
  resource_group_name                     = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  sku                                     = each.value.sku
  retention_in_days                       = each.value.retention_in_days
  daily_quota_gb                          = each.value.daily_quota_gb
  allow_resource_only_permissions         = each.value.allow_resource_only_permissions
  local_authentication_enabled            = each.value.local_authentication_enabled
  internet_ingestion_access_type          = each.value.internet_ingestion_access_type
  internet_query_access_type              = each.value.internet_query_access_type
  reservation_capacity_in_gb_per_day      = each.value.reservation_capacity_in_gb_per_day
  data_collection_rule_id                 = each.value.data_collection_rule_id
  immediate_data_purge_on_30_days_enabled = each.value.immediate_data_purge_on_30_days_enabled

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_sentinel_log_analytics_workspace_onboarding" "this" {
  for_each = { for k, v in local.log_analytics_workspaces : k => v if v.sentinel_enabled }

  workspace_id = azurerm_log_analytics_workspace.this[each.key].id
}

resource "azurerm_role_assignment" "log_analytics" {
  for_each = local.log_analytics_role_assignments

  scope                = azurerm_log_analytics_workspace.this[each.value.workspace].id
  role_definition_name = each.value.role
  principal_id         = local.principal_object_ids["${each.value.kind}/${each.value.principal}"]
}
