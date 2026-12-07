locals {
  postgresql_flexible_servers = var.postgresql_flexible_servers != null ? var.postgresql_flexible_servers : {}

  # Replicas reference their source server, so they live in a separate resource
  postgresql_primary_servers = { for k, v in local.postgresql_flexible_servers : k => v if v.create_mode != "Replica" }
  postgresql_replica_servers = { for k, v in local.postgresql_flexible_servers : k => v if v.create_mode == "Replica" }

  # Servers whose password goes through the write-only argument
  postgresql_wo_servers = { for k, v in local.postgresql_primary_servers : k => v if v.administrator_password_wo != null }

  postgresql_server_names = {
    for k, v in local.postgresql_flexible_servers :
    k => v.name != null ? v.name : lower("${var.project_name}-${k}-${var.environment}-${local.location_abbreviation}")
  }

  # Server ID per key, primaries and replicas alike
  postgresql_server_ids = merge(
    { for k, v in azurerm_postgresql_flexible_server.this : k => v.id },
    { for k, v in azurerm_postgresql_flexible_server.replica : k => v.id },
  )

  # The password the server actually uses (stored in the key vault)
  postgresql_admin_passwords = merge(
    { for k, v in random_password.postgresql_server : k => v.result },
    { for k, v in random_password.postgresql_server_wo : k => v.result },
  )

  # Private endpoints: filtered on caller-provided keys only, so the set is known at plan time
  postgresql_private_endpoints = { for k, v in local.postgresql_flexible_servers : k => v if v.subnet_key != null || v.subnet_id != null }

  postgresql_databases = merge([
    for server_key, server in local.postgresql_flexible_servers : {
      for db_key, db in coalesce(server.databases, {}) :
      "${server_key}-${db_key}" => {
        server           = server_key
        database         = db_key
        database_details = db
      }
    }
  ]...)

  postgresql_firewall_rules = merge(
    merge([
      for server_key, server in local.postgresql_flexible_servers : {
        for rule_key, rule in coalesce(server.firewall_rules, {}) :
        "${server_key}-${rule_key}" => {
          server           = server_key
          name             = rule.name != null ? rule.name : rule_key
          start_ip_address = rule.start_ip_address
          end_ip_address   = rule.end_ip_address
        }
      }
    ]...),
    {
      for server_key, server in local.postgresql_flexible_servers :
      "${server_key}-AllowAllAzureServicesAndResourcesWithinAzureIps" => {
        server           = server_key
        name             = "AllowAllAzureServicesAndResourcesWithinAzureIps"
        start_ip_address = "0.0.0.0"
        end_ip_address   = "0.0.0.0"
      } if server.allow_azure_services
    }
  )

  # Each server's referenced web app and its possible outbound IPs.
  # The IPs are known only once the web app exists: when the web app is created in the
  # same apply, the firewall rules below cannot be planned (unknown for_each keys).
  postgresql_webapp_firewall_rules = {
    for server_key, server in local.postgresql_flexible_servers :
    server_key => {
      webapp_key = server.allow_firewall_webapp
      ips        = azurerm_linux_web_app.this[server.allow_firewall_webapp].possible_outbound_ip_address_list
    }
    if server.allow_firewall_webapp != null
  }

  postgresql_webapp_firewall_rule_map = {
    for rule in flatten([
      for server_key, info in local.postgresql_webapp_firewall_rules : [
        for ip in info.ips : {
          webapp_key     = info.webapp_key
          postgresql_key = server_key
          ip             = ip
        }
      ]
    ]) : "${rule.postgresql_key}/allow-webapp-${rule.webapp_key}-${replace(rule.ip, ".", "-")}" => rule
  }

  postgresql_diagnostic_settings = merge([
    for server_key, server in local.postgresql_flexible_servers : {
      for diag_key, diag in coalesce(server.diagnostic_settings, {}) :
      "${server_key}-${diag_key}" => merge(diag, {
        server = server_key
        key    = diag_key
      })
      if diag.log_analytics_workspace_key != null || diag.log_analytics_workspace_id != null || diag.storage_account_id != null || diag.eventhub_authorization_rule_id != null
    }
  ]...)
}

resource "random_password" "postgresql_server" {
  for_each = { for k, v in local.postgresql_primary_servers : k => v if v.administrator_password_wo == null }

  length           = 20
  lower            = true
  upper            = true
  numeric          = true
  special          = true
  override_special = "!#$%"
}

resource "random_password" "postgresql_server_wo" {
  for_each = local.postgresql_wo_servers

  length           = 20
  lower            = true
  upper            = true
  numeric          = true
  special          = true
  override_special = "!#$%"
}

resource "azurerm_user_assigned_identity" "pg" {
  for_each = {
    for k, v in local.postgresql_flexible_servers :
    k => v if try(v.identity.type == "UserAssigned" && v.identity.identity_ids == null, false)
  }

  name                = "${var.project_name}-${each.key}-pg-uami-${var.environment}"
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location            = coalesce(each.value.location, azurerm_resource_group.this.location)

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}

resource "azurerm_postgresql_flexible_server" "this" {
  for_each = local.postgresql_primary_servers

  name                = local.postgresql_server_names[each.key]
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location            = coalesce(each.value.location, azurerm_resource_group.this.location)

  administrator_login               = each.value.administrator_login
  administrator_password            = each.value.administrator_password_wo == null ? random_password.postgresql_server[each.key].result : null
  administrator_password_wo         = each.value.administrator_password_wo != null ? random_password.postgresql_server_wo[each.key].result : null
  administrator_password_wo_version = each.value.administrator_password_wo != null ? coalesce(each.value.administrator_password_wo_version, 1) : null

  version      = each.value.version
  sku_name     = each.value.sku_name
  zone         = each.value.zone
  storage_mb   = each.value.storage_mb
  storage_tier = each.value.storage_tier

  create_mode                       = each.value.create_mode
  source_server_id                  = each.value.source_server_id
  point_in_time_restore_time_in_utc = each.value.point_in_time_restore_time_in_utc

  # VNet integration (private access) versus public access
  delegated_subnet_id = (
    each.value.delegated_subnet_key != null ? local.subnet_ids[each.value.delegated_subnet_key] : each.value.delegated_subnet_id
  )
  private_dns_zone_id = (
    each.value.delegated_subnet_key != null || each.value.delegated_subnet_id != null
    ) ? (
    each.value.private_dns_zone_key != null ? local.private_dns_zone_ids[each.value.private_dns_zone_key] : each.value.private_dns_zone_id
  ) : null
  public_network_access_enabled = (
    each.value.delegated_subnet_key != null || each.value.delegated_subnet_id != null
  ) ? false : each.value.public_network_access_enabled

  auto_grow_enabled            = each.value.auto_grow_enabled
  backup_retention_days        = each.value.backup_retention_days
  geo_redundant_backup_enabled = each.value.geo_redundant_backup_enabled

  authentication {
    password_auth_enabled         = each.value.password_auth_enabled
    active_directory_auth_enabled = each.value.active_directory_auth_enabled
    tenant_id                     = each.value.active_directory_auth_enabled ? data.azurerm_client_config.current.tenant_id : null
  }

  dynamic "identity" {
    for_each = each.value.identity != null ? [each.value.identity] : []

    content {
      type = identity.value.type
      identity_ids = identity.value.type == "UserAssigned" ? (
        identity.value.identity_ids != null ? identity.value.identity_ids : [azurerm_user_assigned_identity.pg[each.key].id]
      ) : null
    }
  }

  dynamic "high_availability" {
    for_each = each.value.high_availability != null ? [each.value.high_availability] : []

    content {
      mode                      = high_availability.value.mode
      standby_availability_zone = high_availability.value.standby_availability_zone
    }
  }

  dynamic "maintenance_window" {
    for_each = each.value.maintenance_window != null ? [each.value.maintenance_window] : []

    content {
      day_of_week  = maintenance_window.value.day_of_week
      start_hour   = maintenance_window.value.start_hour
      start_minute = maintenance_window.value.start_minute
    }
  }

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}

resource "azurerm_postgresql_flexible_server" "replica" {
  for_each = local.postgresql_replica_servers

  name                = local.postgresql_server_names[each.key]
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location            = coalesce(each.value.location, azurerm_resource_group.this.location)

  # Login and password are inherited from the source server
  create_mode = "Replica"
  source_server_id = (
    each.value.source_server_key != null ? azurerm_postgresql_flexible_server.this[each.value.source_server_key].id : each.value.source_server_id
  )

  version      = each.value.version
  sku_name     = each.value.sku_name
  zone         = each.value.zone
  storage_mb   = each.value.storage_mb
  storage_tier = each.value.storage_tier

  delegated_subnet_id = (
    each.value.delegated_subnet_key != null ? local.subnet_ids[each.value.delegated_subnet_key] : each.value.delegated_subnet_id
  )
  private_dns_zone_id = (
    each.value.delegated_subnet_key != null || each.value.delegated_subnet_id != null
    ) ? (
    each.value.private_dns_zone_key != null ? local.private_dns_zone_ids[each.value.private_dns_zone_key] : each.value.private_dns_zone_id
  ) : null
  public_network_access_enabled = (
    each.value.delegated_subnet_key != null || each.value.delegated_subnet_id != null
  ) ? false : each.value.public_network_access_enabled

  auto_grow_enabled            = each.value.auto_grow_enabled
  backup_retention_days        = each.value.backup_retention_days
  geo_redundant_backup_enabled = each.value.geo_redundant_backup_enabled

  authentication {
    password_auth_enabled         = each.value.password_auth_enabled
    active_directory_auth_enabled = each.value.active_directory_auth_enabled
    tenant_id                     = each.value.active_directory_auth_enabled ? data.azurerm_client_config.current.tenant_id : null
  }

  dynamic "identity" {
    for_each = each.value.identity != null ? [each.value.identity] : []

    content {
      type = identity.value.type
      identity_ids = identity.value.type == "UserAssigned" ? (
        identity.value.identity_ids != null ? identity.value.identity_ids : [azurerm_user_assigned_identity.pg[each.key].id]
      ) : null
    }
  }

  dynamic "maintenance_window" {
    for_each = each.value.maintenance_window != null ? [each.value.maintenance_window] : []

    content {
      day_of_week  = maintenance_window.value.day_of_week
      start_hour   = maintenance_window.value.start_hour
      start_minute = maintenance_window.value.start_minute
    }
  }

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}

resource "azurerm_key_vault_secret" "postgres_password" {
  for_each = local.postgresql_primary_servers

  name         = each.value.administrator_password_secret_name != null ? each.value.administrator_password_secret_name : "${local.postgresql_server_names[each.key]}-password"
  value        = local.postgresql_admin_passwords[each.key]
  key_vault_id = each.value.key_vault_key != null ? local.key_vault_ids[each.value.key_vault_key] : each.value.key_vault_id

  tags = local.common_tags

  # Data-plane writes and deletes need RBAC on the vault; keep the role
  # assignments alive until the secret is gone on destroy.
  depends_on = [
    azurerm_postgresql_flexible_server.this,
    azurerm_role_assignment.key_vault,
    azurerm_role_assignment.key_vault_provider_access,
  ]
}

resource "azurerm_private_endpoint" "postgres" {
  for_each = local.postgresql_private_endpoints

  name                          = "${local.postgresql_server_names[each.key]}-pe"
  resource_group_name           = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location                      = coalesce(each.value.location, azurerm_resource_group.this.location)
  subnet_id                     = each.value.subnet_key != null ? local.subnet_ids[each.value.subnet_key] : each.value.subnet_id
  custom_network_interface_name = "${local.postgresql_server_names[each.key]}-pe-nic"

  private_service_connection {
    name                           = "${local.postgresql_server_names[each.key]}-psc"
    private_connection_resource_id = local.postgresql_server_ids[each.key]
    subresource_names              = ["postgresqlServer"]
    is_manual_connection           = false
  }

  dynamic "private_dns_zone_group" {
    for_each = each.value.private_dns_zone_key != null || each.value.private_dns_zone_id != null ? [1] : []

    content {
      name = "${each.key}-dns-zone-group"
      private_dns_zone_ids = [
        each.value.private_dns_zone_key != null ? local.private_dns_zone_ids[each.value.private_dns_zone_key] : each.value.private_dns_zone_id
      ]
    }
  }

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}

resource "azurerm_postgresql_flexible_server_database" "this" {
  for_each = local.postgresql_databases

  name      = each.value.database_details.name != null ? each.value.database_details.name : each.value.database
  charset   = each.value.database_details.charset
  collation = each.value.database_details.collation
  server_id = local.postgresql_server_ids[each.value.server]
}

resource "azurerm_postgresql_flexible_server_firewall_rule" "this" {
  for_each = local.postgresql_firewall_rules

  name             = each.value.name
  server_id        = local.postgresql_server_ids[each.value.server]
  start_ip_address = each.value.start_ip_address
  end_ip_address   = each.value.end_ip_address
}

resource "azurerm_postgresql_flexible_server_firewall_rule" "linux_webapp" {
  for_each = local.postgresql_webapp_firewall_rule_map

  name             = "allow-webapp-${each.value.webapp_key}-${replace(each.value.ip, ".", "-")}"
  server_id        = local.postgresql_server_ids[each.value.postgresql_key]
  start_ip_address = each.value.ip
  end_ip_address   = each.value.ip

  depends_on = [azurerm_linux_web_app.this]
}

resource "azurerm_monitor_diagnostic_setting" "postgresql_diagnostic" {
  for_each = local.postgresql_diagnostic_settings

  name               = each.value.name != null ? each.value.name : "${var.project_name}-${each.value.server}-${var.environment}-${local.location_abbreviation}-${each.value.key}-diagnostic"
  target_resource_id = local.postgresql_server_ids[each.value.server]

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
