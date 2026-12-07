locals {
  event_hub_namespaces = var.event_hub_namespaces != null ? var.event_hub_namespaces : {}

  event_hub_namespace_names = {
    for k, v in local.event_hub_namespaces :
    k => v.name != null ? v.name : lower("${var.project_name}-${k}-eventhub-${var.environment}-${local.location_abbreviation}")
  }

  # Every event hub of every namespace, keyed "<namespace_key>-<event_hub_key>"
  event_hubs = merge([
    for namespace_key, namespace in local.event_hub_namespaces : {
      for event_hub_key, event_hub in coalesce(namespace.event_hubs, {}) :
      "${namespace_key}-${event_hub_key}" => {
        namespace_key = namespace_key
        event_hub_key = event_hub_key
        event_hub     = event_hub
      }
    }
  ]...)

  # Private endpoints: filtered on caller-provided keys only, so the set is known at plan time
  event_hub_private_endpoints = { for k, v in local.event_hub_namespaces : k => v if v.subnet_key != null || v.subnet_id != null }
}

resource "azurerm_eventhub_namespace" "this" {
  for_each = local.event_hub_namespaces

  name                          = local.event_hub_namespace_names[each.key]
  location                      = coalesce(each.value.location, azurerm_resource_group.this.location)
  resource_group_name           = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  sku                           = each.value.sku
  capacity                      = each.value.capacity
  auto_inflate_enabled          = each.value.auto_inflate_enabled
  maximum_throughput_units      = each.value.maximum_throughput_units
  local_authentication_enabled  = each.value.local_authentication_enabled
  public_network_access_enabled = each.value.public_network_access_enabled
  minimum_tls_version           = each.value.minimum_tls_version

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}

resource "azurerm_eventhub" "this" {
  for_each = local.event_hubs

  name            = each.value.event_hub.name != null ? each.value.event_hub.name : "${var.project_name}-${each.value.event_hub_key}-eventhub-${var.environment}"
  namespace_id    = azurerm_eventhub_namespace.this[each.value.namespace_key].id
  partition_count = each.value.event_hub.partition_count

  retention_description {
    cleanup_policy                    = each.value.event_hub.cleanup_policy
    retention_time_in_hours           = lower(each.value.event_hub.cleanup_policy) == "delete" ? each.value.event_hub.message_retention * 24 : null
    tombstone_retention_time_in_hours = lower(each.value.event_hub.cleanup_policy) == "compact" ? each.value.event_hub.message_retention * 24 : null
  }
}

resource "azurerm_private_endpoint" "event_hub_namespace" {
  for_each = local.event_hub_private_endpoints

  name                          = "${local.event_hub_namespace_names[each.key]}-pe"
  location                      = coalesce(each.value.location, azurerm_resource_group.this.location)
  resource_group_name           = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  subnet_id                     = each.value.subnet_key != null ? local.subnet_ids[each.value.subnet_key] : each.value.subnet_id
  custom_network_interface_name = "${local.event_hub_namespace_names[each.key]}-pe-nic"

  private_service_connection {
    name                           = "${local.event_hub_namespace_names[each.key]}-pe-psc"
    private_connection_resource_id = azurerm_eventhub_namespace.this[each.key].id
    is_manual_connection           = false
    subresource_names              = ["namespace"]
  }

  dynamic "private_dns_zone_group" {
    for_each = each.value.private_dns_zone_key != null || each.value.private_dns_zone_id != null ? [1] : []

    content {
      name = "${local.event_hub_namespace_names[each.key]}-pe-dns-zone-group"
      private_dns_zone_ids = [
        each.value.private_dns_zone_key != null ? local.private_dns_zone_ids[each.value.private_dns_zone_key] : each.value.private_dns_zone_id
      ]
    }
  }

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}
