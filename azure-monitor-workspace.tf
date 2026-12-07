locals {
  azure_monitor_workspaces = var.azure_monitor_workspaces != null ? var.azure_monitor_workspaces : {}

  # Workspace ID per key; Grafana links a workspace with `azure_monitor_workspace_keys`
  azure_monitor_workspace_ids = { for k, v in azurerm_monitor_workspace.this : k => v.id }
}

resource "azurerm_monitor_workspace" "this" {
  for_each = local.azure_monitor_workspaces

  name                          = each.value.name != null ? each.value.name : lower("${local.project_short_name}-${each.key}-${var.environment}-mon-workspace")
  resource_group_name           = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location                      = coalesce(each.value.location, azurerm_resource_group.this.location)
  public_network_access_enabled = each.value.public_network_access_enabled

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}
