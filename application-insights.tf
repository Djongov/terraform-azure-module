locals {
  application_insights = var.application_insights != null ? var.application_insights : {}

  # Per key; other resources reference a component with `application_insights_key`
  application_insights_ids                = { for k, v in azurerm_application_insights.this : k => v.id }
  application_insights_connection_strings = { for k, v in azurerm_application_insights.this : k => v.connection_string }
}

resource "azurerm_application_insights" "this" {
  for_each = local.application_insights

  name                                 = each.value.name != null ? each.value.name : lower("${local.project_short_name}-${each.key}-appinsight-${substr(var.environment, 0, 3)}-${local.location_abbreviation}")
  location                             = coalesce(each.value.location, azurerm_resource_group.this.location)
  resource_group_name                  = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  application_type                     = each.value.application_type
  workspace_id                         = each.value.log_analytics_workspace_key != null ? local.log_analytics_workspace_ids[each.value.log_analytics_workspace_key] : each.value.log_analytics_workspace_id
  daily_data_cap_in_gb                 = each.value.daily_data_cap_in_gb
  daily_data_cap_notifications_enabled = each.value.daily_data_cap_notifications_enabled
  retention_in_days                    = each.value.retention_in_days
  sampling_percentage                  = each.value.sampling_percentage
  ip_masking_enabled                   = each.value.ip_masking_enabled
  local_authentication_enabled         = each.value.local_authentication_enabled
  internet_ingestion_enabled           = each.value.internet_ingestion_enabled
  internet_query_enabled               = each.value.internet_query_enabled

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}
