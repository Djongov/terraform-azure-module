locals {
  app_service_plans = var.app_service_plans != null ? var.app_service_plans : {}

  # Plans may sit in a different location than the resource group; apps on a plan inherit its location
  app_service_plan_locations = { for k, v in local.app_service_plans : k => coalesce(v.location, var.location) }

  location_abbreviation_app_service_plan = {
    for k, v in local.app_service_plans : k => lookup(local.location_abbreviations, local.app_service_plan_locations[k], "")
  }
}

resource "azurerm_service_plan" "this" {
  for_each = local.app_service_plans

  # Name: explicit name, else <project>-<key>-farm-<env>-<location> when `key` is set, else <project>-farm-<env>-<location>
  name = each.value.name != null ? each.value.name : (
    each.value.key != null
    ? lower("${local.project_short_name}-${each.value.key}-farm-${var.environment}-${local.location_abbreviation_app_service_plan[each.key]}")
    : lower("${local.project_short_name}-farm-${var.environment}-${local.location_abbreviation_app_service_plan[each.key]}")
  )
  location                 = local.app_service_plan_locations[each.key]
  resource_group_name      = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  os_type                  = each.value.os_type
  sku_name                 = each.value.sku
  worker_count             = each.value.worker_count
  zone_balancing_enabled   = each.value.zone_balancing_enabled
  per_site_scaling_enabled = each.value.per_site_scaling_enabled

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}
