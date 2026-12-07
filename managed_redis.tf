locals {
  managed_redis_clusters = var.managed_redis_clusters != null ? var.managed_redis_clusters : {}

  managed_redis_names = {
    for k, v in local.managed_redis_clusters :
    k => v.name != null ? v.name : "${var.project_name}-${k}-redis-${var.environment}-${local.location_abbreviation}"
  }

  # Private endpoints: filtered on caller-provided keys only, so the set is known at plan time
  managed_redis_private_endpoints = { for k, v in local.managed_redis_clusters : k => v if v.subnet_key != null || v.subnet_id != null }

  managed_redis_diagnostic_settings = merge([
    for cluster_key, cluster in local.managed_redis_clusters : {
      for diag_key, diag in coalesce(cluster.diagnostic_settings, {}) :
      "${cluster_key}-${diag_key}" => merge(diag, {
        cluster = cluster_key
        key     = diag_key
      })
      if diag.log_analytics_workspace_key != null || diag.log_analytics_workspace_id != null || diag.storage_account_id != null || diag.eventhub_authorization_rule_id != null
    }
  ]...)

  # One secret per (cluster, key type), only for clusters with access keys enabled. The provider
  # exports the keys only then. Free of resource references so the keys are known at plan time.
  managed_redis_access_key_secrets = merge([
    for cluster_key, cluster in local.managed_redis_clusters : {
      for key_type in ["primary", "secondary"] :
      "${cluster_key}-${key_type}" => {
        cluster       = cluster_key
        key_type      = key_type
        key_vault_key = cluster.key_vault_key
        key_vault_id  = cluster.key_vault_id
      }
    }
    if cluster.default_database.access_keys_authentication_enabled
  ]...)
}

resource "azurerm_managed_redis" "this" {
  for_each = local.managed_redis_clusters

  name                      = local.managed_redis_names[each.key]
  resource_group_name       = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location                  = coalesce(each.value.location, azurerm_resource_group.this.location)
  sku_name                  = each.value.sku_name
  high_availability_enabled = each.value.high_availability_enabled
  public_network_access     = each.value.public_network_access

  default_database {
    access_keys_authentication_enabled            = each.value.default_database.access_keys_authentication_enabled
    client_protocol                               = each.value.default_database.client_protocol
    clustering_policy                             = each.value.default_database.clustering_policy
    eviction_policy                               = each.value.default_database.eviction_policy
    persistence_redis_database_backup_frequency   = each.value.default_database.persistence_redis_database_backup_frequency
    persistence_append_only_file_backup_frequency = each.value.default_database.persistence_append_only_file_backup_frequency
    geo_replication_group_name                    = each.value.default_database.geo_replication_group_name
  }

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}

resource "azurerm_key_vault_secret" "managed_redis_access_key" {
  for_each = local.managed_redis_access_key_secrets

  name = "${local.managed_redis_names[each.value.cluster]}-access-key-${each.value.key_type}"
  value = each.value.key_type == "primary" ? (
    azurerm_managed_redis.this[each.value.cluster].default_database[0].primary_access_key
    ) : (
    azurerm_managed_redis.this[each.value.cluster].default_database[0].secondary_access_key
  )
  key_vault_id = each.value.key_vault_key != null ? local.key_vault_ids[each.value.key_vault_key] : each.value.key_vault_id

  tags = local.common_tags

  # Data-plane writes and deletes need RBAC on the vault; keep the role
  # assignments alive until the secret is gone on destroy.
  depends_on = [
    azurerm_role_assignment.key_vault,
    azurerm_role_assignment.key_vault_provider_access,
  ]
}

resource "azurerm_private_endpoint" "managed_redis" {
  for_each = local.managed_redis_private_endpoints

  name                          = "${local.managed_redis_names[each.key]}-pe"
  location                      = coalesce(each.value.location, azurerm_resource_group.this.location)
  resource_group_name           = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  subnet_id                     = each.value.subnet_key != null ? local.subnet_ids[each.value.subnet_key] : each.value.subnet_id
  custom_network_interface_name = "${local.managed_redis_names[each.key]}-pe-nic"

  private_service_connection {
    name                           = "${local.managed_redis_names[each.key]}-pe-psc"
    private_connection_resource_id = azurerm_managed_redis.this[each.key].id
    is_manual_connection           = false
    subresource_names              = ["redisEnterprise"]
  }

  dynamic "private_dns_zone_group" {
    for_each = each.value.private_dns_zone_key != null || each.value.private_dns_zone_id != null ? [1] : []

    content {
      name = "${local.managed_redis_names[each.key]}-pe-dns-zone-group"
      private_dns_zone_ids = [
        each.value.private_dns_zone_key != null ? local.private_dns_zone_ids[each.value.private_dns_zone_key] : each.value.private_dns_zone_id
      ]
    }
  }

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}

resource "azurerm_monitor_diagnostic_setting" "managed_redis_diagnostic" {
  for_each = {
    for k, v in local.managed_redis_diagnostic_settings : k => v
    if length([for cat, enabled in v.log_categories : cat if enabled == true && cat != "ConnectionEvents"]) > 0
  }

  name               = each.value.name != null ? each.value.name : "${local.managed_redis_names[each.value.cluster]}-${each.value.key}-diagnostic"
  target_resource_id = azurerm_managed_redis.this[each.value.cluster].id

  log_analytics_workspace_id     = each.value.log_analytics_workspace_key != null ? local.log_analytics_workspace_ids[each.value.log_analytics_workspace_key] : each.value.log_analytics_workspace_id
  storage_account_id             = each.value.storage_account_id
  eventhub_name                  = each.value.eventhub_namespace
  eventhub_authorization_rule_id = each.value.eventhub_authorization_rule_id

  dynamic "enabled_metric" {
    for_each = try(each.value.log_categories.AllMetrics, false) == true ? ["AllMetrics"] : []
    content {
      category = enabled_metric.value
    }
  }
}

# Connection audit logs are emitted by the default database child resource
resource "azurerm_monitor_diagnostic_setting" "managed_redis_audit_diagnostic" {
  for_each = { for k, v in local.managed_redis_diagnostic_settings : k => v if try(v.log_categories.ConnectionEvents, false) == true }

  name               = each.value.name != null ? "${each.value.name}-audit" : "${local.managed_redis_names[each.value.cluster]}-${each.value.key}-audit-diagnostic"
  target_resource_id = "${azurerm_managed_redis.this[each.value.cluster].id}/databases/default"

  log_analytics_workspace_id     = each.value.log_analytics_workspace_key != null ? local.log_analytics_workspace_ids[each.value.log_analytics_workspace_key] : each.value.log_analytics_workspace_id
  storage_account_id             = each.value.storage_account_id
  eventhub_name                  = each.value.eventhub_namespace
  eventhub_authorization_rule_id = each.value.eventhub_authorization_rule_id

  enabled_log {
    category_group = "audit"
  }
}
