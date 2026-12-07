locals {
  redis_cache_servers = var.redis_cache_servers != null ? var.redis_cache_servers : {}

  redis_cache_names = {
    for k, v in local.redis_cache_servers :
    k => v.name != null ? v.name : "${var.project_name}-${k}-${var.environment}-${local.location_abbreviation}"
  }

  # Private endpoints: filtered on caller-provided keys only, so the set is known at plan time
  redis_private_endpoints = { for k, v in local.redis_cache_servers : k => v if v.subnet_key != null || v.subnet_id != null }

  # "Data Owner" for the system-assigned identity of web apps of this module, plus any other principals.
  # Keyed by caller-provided keys; principal IDs are resolved in the resource.
  redis_access_policy_assignments = merge(
    merge([
      for redis_key, redis in local.redis_cache_servers : {
        for app_key in coalesce(redis.web_app_identity_integrations, []) :
        "${redis_key}/webapp/${app_key}" => {
          redis_key          = redis_key
          web_app_key        = app_key
          object_id          = null
          object_id_alias    = null
          access_policy_name = "Data Owner"
        }
      }
    ]...),
    merge([
      for redis_key, redis in local.redis_cache_servers : {
        for assignment_key, assignment in coalesce(redis.data_access_policy_assignments, {}) :
        "${redis_key}/principal/${assignment_key}" => {
          redis_key          = redis_key
          web_app_key        = null
          object_id          = assignment.object_id
          object_id_alias    = coalesce(assignment.object_id_alias, assignment_key)
          access_policy_name = assignment.access_policy_name
        }
      }
    ]...)
  )

  # Redis firewall rule names allow only letters, digits and underscores
  redis_firewall_rules = merge([
    for redis_key, redis in local.redis_cache_servers : {
      for rule_key, rule in coalesce(redis.firewall_rules, {}) :
      "${redis_key}-${rule_key}" => {
        server           = redis_key
        name             = rule.name != null ? rule.name : replace(rule_key, "/[^A-Za-z0-9_]/", "_")
        start_ip_address = rule.start_ip_address
        end_ip_address   = rule.end_ip_address
      }
    }
  ]...)

  # Each cache's referenced web app and its possible outbound IPs.
  # The IPs are known only once the web app exists: when the web app is created in the
  # same apply, the firewall rules below cannot be planned (unknown for_each keys).
  redis_webapp_firewall_rules = {
    for redis_key, redis in local.redis_cache_servers :
    redis_key => {
      webapp_key = redis.allow_firewall_webapp
      ips        = azurerm_linux_web_app.this[redis.allow_firewall_webapp].possible_outbound_ip_address_list
    }
    if redis.allow_firewall_webapp != null
  }

  redis_webapp_firewall_rule_map = {
    for rule in flatten([
      for redis_key, info in local.redis_webapp_firewall_rules : [
        for ip in info.ips : {
          webapp_key = info.webapp_key
          redis_key  = redis_key
          ip         = ip
        }
      ]
    ]) : "${rule.redis_key}/${rule.webapp_key}/${rule.ip}" => rule
  }

  redis_diagnostic_settings = merge([
    for redis_key, redis in local.redis_cache_servers : {
      for diag_key, diag in coalesce(redis.diagnostic_settings, {}) :
      "${redis_key}-${diag_key}" => merge(diag, {
        server = redis_key
        key    = diag_key
      })
      if diag.log_analytics_workspace_key != null || diag.log_analytics_workspace_id != null || diag.storage_account_id != null || diag.eventhub_authorization_rule_id != null
    }
  ]...)
}

resource "azurerm_redis_cache" "this" {
  for_each = local.redis_cache_servers

  name                               = local.redis_cache_names[each.key]
  location                           = coalesce(each.value.location, azurerm_resource_group.this.location)
  resource_group_name                = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  capacity                           = each.value.capacity
  family                             = each.value.family
  sku_name                           = each.value.sku_name
  redis_version                      = each.value.redis_version
  zones                              = each.value.zones
  minimum_tls_version                = each.value.minimum_tls_version
  non_ssl_port_enabled               = false
  public_network_access_enabled      = each.value.public_network_access_enabled
  access_keys_authentication_enabled = each.value.access_keys_authentication_enabled

  redis_configuration {
    active_directory_authentication_enabled = each.value.active_directory_authentication_enabled
  }

  dynamic "patch_schedule" {
    for_each = each.value.patch_schedule != null ? [each.value.patch_schedule] : []
    content {
      day_of_week        = patch_schedule.value.day_of_week
      start_hour_utc     = patch_schedule.value.start_hour_utc
      maintenance_window = patch_schedule.value.maintenance_window
    }
  }

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}

# The web app needs a system-assigned identity
resource "azurerm_redis_cache_access_policy_assignment" "this" {
  for_each = local.redis_access_policy_assignments

  name               = replace(each.key, "/[^A-Za-z0-9-]/", "-")
  redis_cache_id     = azurerm_redis_cache.this[each.value.redis_key].id
  access_policy_name = each.value.access_policy_name
  object_id          = each.value.web_app_key != null ? azurerm_linux_web_app.this[each.value.web_app_key].identity[0].principal_id : each.value.object_id
  object_id_alias    = each.value.web_app_key != null ? azurerm_linux_web_app.this[each.value.web_app_key].name : each.value.object_id_alias
}

resource "azurerm_private_endpoint" "redis" {
  for_each = local.redis_private_endpoints

  name                          = "${local.redis_cache_names[each.key]}-pe"
  location                      = coalesce(each.value.location, azurerm_resource_group.this.location)
  resource_group_name           = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  subnet_id                     = each.value.subnet_key != null ? local.subnet_ids[each.value.subnet_key] : each.value.subnet_id
  custom_network_interface_name = "${local.redis_cache_names[each.key]}-pe-nic"

  private_service_connection {
    name                           = "${local.redis_cache_names[each.key]}-pe-psc"
    private_connection_resource_id = azurerm_redis_cache.this[each.key].id
    is_manual_connection           = false
    subresource_names              = ["redisCache"]
  }

  dynamic "private_dns_zone_group" {
    for_each = each.value.private_dns_zone_key != null || each.value.private_dns_zone_id != null ? [1] : []

    content {
      name = "${local.redis_cache_names[each.key]}-pe-dns-zone-group"
      private_dns_zone_ids = [
        each.value.private_dns_zone_key != null ? local.private_dns_zone_ids[each.value.private_dns_zone_key] : each.value.private_dns_zone_id
      ]
    }
  }

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}

resource "azurerm_redis_firewall_rule" "this" {
  for_each = local.redis_firewall_rules

  name                = each.value.name
  redis_cache_name    = azurerm_redis_cache.this[each.value.server].name
  resource_group_name = azurerm_redis_cache.this[each.value.server].resource_group_name
  start_ip            = each.value.start_ip_address
  end_ip              = each.value.end_ip_address
}

resource "azurerm_redis_firewall_rule" "linux_webapp" {
  for_each = local.redis_webapp_firewall_rule_map

  name                = replace("allow_webapp_${each.value.webapp_key}_${each.value.ip}", "/[^A-Za-z0-9_]/", "_")
  redis_cache_name    = azurerm_redis_cache.this[each.value.redis_key].name
  resource_group_name = azurerm_redis_cache.this[each.value.redis_key].resource_group_name
  start_ip            = each.value.ip
  end_ip              = each.value.ip

  depends_on = [azurerm_linux_web_app.this]
}

resource "azurerm_monitor_diagnostic_setting" "redis" {
  for_each = local.redis_diagnostic_settings

  name               = each.value.name != null ? each.value.name : "${local.redis_cache_names[each.value.server]}-${each.value.key}-diagnostic"
  target_resource_id = azurerm_redis_cache.this[each.value.server].id

  log_analytics_workspace_id     = each.value.log_analytics_workspace_key != null ? local.log_analytics_workspace_ids[each.value.log_analytics_workspace_key] : each.value.log_analytics_workspace_id
  storage_account_id             = each.value.storage_account_id
  eventhub_name                  = each.value.eventhub_namespace
  eventhub_authorization_rule_id = each.value.eventhub_authorization_rule_id

  dynamic "enabled_log" {
    for_each = { for cat, enabled in each.value.log_categories : cat => enabled if enabled == true && cat != "AllMetrics" }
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
