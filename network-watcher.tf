locals {
  network_watchers = var.network_watchers != null ? var.network_watchers : {}

  vnet_subnets_with_flow_logs = {
    for k, v in local.vnet_subnets : k => v if v.flow_logs != null
  }

  # Workspaces referenced by ID need a lookup for workspace_id (GUID) and location
  flow_log_external_workspaces = {
    for k, v in local.vnet_subnets_with_flow_logs :
    k => v.flow_logs.log_analytics_workspace_id
    if v.flow_logs.log_analytics_workspace_key == null && v.flow_logs.log_analytics_workspace_id != null
  }
}

resource "azurerm_network_watcher" "this" {
  for_each = local.network_watchers

  name                = each.value.name != null ? each.value.name : lower("${local.project_short_name}-${each.key}-${var.environment}-network-watcher")
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location            = coalesce(each.value.location, azurerm_resource_group.this.location)

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

data "azurerm_log_analytics_workspace" "flow_logs" {
  for_each = local.flow_log_external_workspaces

  name                = split("/", each.value)[8]
  resource_group_name = split("/", each.value)[4]
}

# Subnet flow logs, configured on var.vnets[*].subnets[*].flow_logs
resource "azurerm_network_watcher_flow_log" "subnet" {
  for_each = local.vnet_subnets_with_flow_logs

  # Either a watcher from var.network_watchers, or an existing one (Azure creates "NetworkWatcher_<region>" in "NetworkWatcherRG")
  network_watcher_name = each.value.flow_logs.network_watcher_key != null ? azurerm_network_watcher.this[each.value.flow_logs.network_watcher_key].name : each.value.flow_logs.network_watcher_name
  resource_group_name  = each.value.flow_logs.network_watcher_key != null ? azurerm_network_watcher.this[each.value.flow_logs.network_watcher_key].resource_group_name : each.value.flow_logs.network_watcher_resource_group_name
  name                 = lower("${var.project_name}-${each.value.vnet_key}-${each.value.subnet_key}-${var.environment}-flowlog")

  target_resource_id = azurerm_subnet.this[each.key].id
  storage_account_id = each.value.flow_logs.storage_account_key != null ? azurerm_storage_account.this[each.value.flow_logs.storage_account_key].id : each.value.flow_logs.storage_account_id
  enabled            = each.value.flow_logs.enabled
  version            = 2

  retention_policy {
    enabled = true
    days    = each.value.flow_logs.retention_policy_in_days
  }

  dynamic "traffic_analytics" {
    for_each = each.value.flow_logs.log_analytics_workspace_key != null || each.value.flow_logs.log_analytics_workspace_id != null ? [1] : []
    content {
      enabled               = each.value.flow_logs.traffic_analytics_enabled
      interval_in_minutes   = each.value.flow_logs.traffic_analytics_interval_in_minutes
      workspace_id          = each.value.flow_logs.log_analytics_workspace_key != null ? azurerm_log_analytics_workspace.this[each.value.flow_logs.log_analytics_workspace_key].workspace_id : data.azurerm_log_analytics_workspace.flow_logs[each.key].workspace_id
      workspace_region      = each.value.flow_logs.log_analytics_workspace_key != null ? azurerm_log_analytics_workspace.this[each.value.flow_logs.log_analytics_workspace_key].location : data.azurerm_log_analytics_workspace.flow_logs[each.key].location
      workspace_resource_id = each.value.flow_logs.log_analytics_workspace_key != null ? azurerm_log_analytics_workspace.this[each.value.flow_logs.log_analytics_workspace_key].id : each.value.flow_logs.log_analytics_workspace_id
    }
  }

  tags = local.common_tags
}
