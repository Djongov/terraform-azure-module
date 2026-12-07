locals {
  vnets = var.vnets != null ? var.vnets : {}

  vnet_names = {
    for k, v in local.vnets :
    k => v.name != null ? v.name : lower("${var.project_name}-${k}-vnet-${var.environment}-${local.location_abbreviation}")
  }

  # Every subnet of every vnet, keyed "<vnet_key>/<subnet_key>"
  vnet_subnets = merge([
    for vnet_key, vnet in local.vnets : {
      for subnet_key, subnet in coalesce(vnet.subnets, {}) :
      "${vnet_key}/${subnet_key}" => merge(subnet, {
        vnet_key   = vnet_key
        subnet_key = subnet_key
      })
    }
  ]...)

  # Subnet IDs other resources consume through `subnet_key = "<vnet_key>/<subnet_key>"`
  subnet_ids = { for k, v in azurerm_subnet.this : k => v.id }

  vnet_subnets_with_nsg = {
    for k, v in local.vnet_subnets : k => v if length(coalesce(v.nsg_rules, {})) > 0
  }

  vnet_nsg_rules = merge([
    for subnet_flat_key, subnet in local.vnet_subnets_with_nsg : {
      for rule_key, rule in subnet.nsg_rules :
      "${subnet_flat_key}/${rule_key}" => merge(rule, {
        subnet_flat_key = subnet_flat_key
        rule_key        = rule_key
      })
    }
  ]...)

  vnet_subnets_with_route_table = {
    for k, v in local.vnet_subnets : k => v if v.route_table != null
  }

  vnet_subnets_with_nat_gateway = {
    for k, v in local.vnet_subnets : k => v if v.nat_gateway_key != null
  }

  # Peerings; bidirectional ones add the reverse peering on the remote vnet
  vnet_peerings = merge([
    for vnet_key, vnet in local.vnets : merge([
      for peering_key, peering in coalesce(vnet.peering, {}) : merge(
        {
          "${vnet_key}/${peering_key}" = {
            vnet_key                = vnet_key
            name                    = coalesce(peering.name, "${local.vnet_names[vnet_key]}-to-${split("/", peering.remote_virtual_network_id)[8]}")
            source_vnet_name        = local.vnet_names[vnet_key]
            source_rg_name          = null # resolved from the vnet resource
            remote_virtual_network  = peering.remote_virtual_network_id
            reverse                 = false
            allow_forwarded_traffic = peering.allow_forwarded_traffic
            allow_gateway_transit   = peering.allow_gateway_transit
            use_remote_gateways     = peering.use_remote_gateways
          }
        },
        peering.bidirectional ? {
          "${vnet_key}/${peering_key}/reverse" = {
            vnet_key                = vnet_key
            name                    = "${coalesce(peering.name, "${local.vnet_names[vnet_key]}-to-${split("/", peering.remote_virtual_network_id)[8]}")}-reverse"
            source_vnet_name        = split("/", peering.remote_virtual_network_id)[8]
            source_rg_name          = split("/", peering.remote_virtual_network_id)[4]
            remote_virtual_network  = null # this module's vnet
            reverse                 = true
            allow_forwarded_traffic = peering.allow_forwarded_traffic
            allow_gateway_transit   = peering.allow_gateway_transit
            use_remote_gateways     = peering.use_remote_gateways
          }
        } : {}
      )
    ]...)
  ]...)

  vnet_diagnostic_settings = merge([
    for vnet_key, vnet in local.vnets : {
      for diag_key, diag in coalesce(vnet.diagnostic_settings, {}) :
      "${vnet_key}/${diag_key}" => merge(diag, {
        vnet_key = vnet_key
        diag_key = diag_key
      })
    }
  ]...)
}

resource "azurerm_virtual_network" "this" {
  for_each = local.vnets

  name                = local.vnet_names[each.key]
  address_space       = each.value.address_space
  dns_servers         = each.value.dns_servers
  location            = coalesce(each.value.location, azurerm_resource_group.this.location)
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_subnet" "this" {
  for_each = local.vnet_subnets

  name                            = each.value.name != null ? each.value.name : "${each.value.subnet_key}-${var.environment}-subnet"
  resource_group_name             = azurerm_virtual_network.this[each.value.vnet_key].resource_group_name
  virtual_network_name            = azurerm_virtual_network.this[each.value.vnet_key].name
  address_prefixes                = [each.value.address_prefix]
  default_outbound_access_enabled = each.value.default_outbound_access_enabled

  dynamic "service_endpoint" {
    for_each = coalesce(each.value.service_endpoints, [])
    content {
      service = service_endpoint.value
    }
  }

  dynamic "delegation" {
    for_each = each.value.delegation != null ? [each.value.delegation] : []
    content {
      name = delegation.value.name

      service_delegation {
        name = delegation.value.delegation_name
        actions = delegation.value.actions != null ? delegation.value.actions : [
          "Microsoft.Network/virtualNetworks/subnets/join/action",
          "Microsoft.Network/virtualNetworks/subnets/prepareNetworkPolicies/action"
        ]
      }
    }
  }
}

resource "azurerm_network_security_group" "subnet" {
  for_each = local.vnet_subnets_with_nsg

  name                = lower("${var.project_name}-${each.value.vnet_key}-${each.value.subnet_key}-${var.environment}-nsg")
  location            = azurerm_virtual_network.this[each.value.vnet_key].location
  resource_group_name = azurerm_virtual_network.this[each.value.vnet_key].resource_group_name

  tags = local.common_tags
}

resource "azurerm_subnet_network_security_group_association" "subnet" {
  for_each = local.vnet_subnets_with_nsg

  subnet_id                 = azurerm_subnet.this[each.key].id
  network_security_group_id = azurerm_network_security_group.subnet[each.key].id
}

resource "azurerm_network_security_rule" "subnet" {
  for_each = local.vnet_nsg_rules

  name      = each.value.rule_key
  priority  = each.value.priority
  direction = each.value.direction
  access    = each.value.access
  protocol  = each.value.protocol

  source_port_range            = each.value.source_port_range
  destination_port_range       = each.value.destination_port_range
  source_address_prefix        = each.value.source_address_prefix
  source_address_prefixes      = each.value.source_address_prefixes
  destination_address_prefix   = each.value.destination_address_prefixes == null ? coalesce(each.value.destination_address_prefix, "*") : null
  destination_address_prefixes = each.value.destination_address_prefixes
  description                  = each.value.description

  network_security_group_name = azurerm_network_security_group.subnet[each.value.subnet_flat_key].name
  resource_group_name         = azurerm_network_security_group.subnet[each.value.subnet_flat_key].resource_group_name
}

resource "azurerm_route_table" "subnet" {
  for_each = local.vnet_subnets_with_route_table

  name                          = lower("${var.project_name}-${each.value.vnet_key}-${each.value.subnet_key}-${var.environment}-route-table")
  location                      = azurerm_virtual_network.this[each.value.vnet_key].location
  resource_group_name           = azurerm_virtual_network.this[each.value.vnet_key].resource_group_name
  bgp_route_propagation_enabled = each.value.route_table.bgp_route_propagation_enabled

  dynamic "route" {
    for_each = coalesce(each.value.route_table.routes, [])
    content {
      name                   = route.value.name
      address_prefix         = route.value.address_prefix
      next_hop_type          = route.value.next_hop_type
      next_hop_in_ip_address = route.value.next_hop_in_ip_address
    }
  }

  tags = merge(
    local.common_tags,
    coalesce(each.value.route_table.tags, {})
  )
}

resource "azurerm_subnet_route_table_association" "subnet" {
  for_each = local.vnet_subnets_with_route_table

  subnet_id      = azurerm_subnet.this[each.key].id
  route_table_id = azurerm_route_table.subnet[each.key].id
}

resource "azurerm_subnet_nat_gateway_association" "subnet" {
  for_each = local.vnet_subnets_with_nat_gateway

  subnet_id      = azurerm_subnet.this[each.key].id
  nat_gateway_id = azurerm_nat_gateway.this[each.value.nat_gateway_key].id
}

resource "azurerm_virtual_network_peering" "this" {
  for_each = local.vnet_peerings

  name                      = each.value.name
  resource_group_name       = each.value.reverse ? each.value.source_rg_name : azurerm_virtual_network.this[each.value.vnet_key].resource_group_name
  virtual_network_name      = each.value.source_vnet_name
  remote_virtual_network_id = each.value.reverse ? azurerm_virtual_network.this[each.value.vnet_key].id : each.value.remote_virtual_network

  allow_forwarded_traffic = each.value.allow_forwarded_traffic
  allow_gateway_transit   = each.value.allow_gateway_transit
  use_remote_gateways     = each.value.use_remote_gateways

  triggers = {
    remote_address_space = join(",", azurerm_virtual_network.this[each.value.vnet_key].address_space)
  }
}

resource "azurerm_monitor_diagnostic_setting" "vnet" {
  for_each = local.vnet_diagnostic_settings

  name               = each.value.name != null ? each.value.name : "${local.vnet_names[each.value.vnet_key]}-${each.value.diag_key}-diagnostic"
  target_resource_id = azurerm_virtual_network.this[each.value.vnet_key].id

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
