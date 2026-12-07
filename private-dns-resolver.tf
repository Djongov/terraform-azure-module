# https://learn.microsoft.com/azure/dns/private-resolver-architecture

locals {
  private_dns_resolvers = var.private_dns_resolvers != null ? var.private_dns_resolvers : {}

  private_dns_resolver_names = {
    for k, v in local.private_dns_resolvers :
    k => v.name != null ? v.name : lower("${var.project_name}-${k}-private-dns-resolver")
  }

  private_dns_resolver_inbound_endpoints = merge([
    for resolver_key, resolver in local.private_dns_resolvers : {
      for ep_key, ep in coalesce(resolver.inbound_endpoints, {}) :
      "${resolver_key}/${ep_key}" => merge(ep, {
        resolver_key = resolver_key
        ep_key       = ep_key
        location     = resolver.location
        tags         = merge(coalesce(resolver.tags, {}), coalesce(ep.tags, {}))
      })
    }
  ]...)

  private_dns_resolver_outbound_endpoints = merge([
    for resolver_key, resolver in local.private_dns_resolvers : {
      for ep_key, ep in coalesce(resolver.outbound_endpoints, {}) :
      "${resolver_key}/${ep_key}" => merge(ep, {
        resolver_key = resolver_key
        ep_key       = ep_key
        location     = resolver.location
        tags         = merge(coalesce(resolver.tags, {}), coalesce(ep.tags, {}))
      })
    }
  ]...)

  # A forwarding ruleset needs at least one outbound endpoint
  private_dns_resolver_rulesets = {
    for k, v in local.private_dns_resolvers : k => v if length(coalesce(v.outbound_endpoints, {})) > 0
  }

  private_dns_resolver_forwarding_rules = merge([
    for resolver_key, resolver in local.private_dns_resolver_rulesets : {
      for rule_key, rule in coalesce(resolver.forwarding_rules, {}) :
      "${resolver_key}/${rule_key}" => merge(rule, {
        resolver_key = resolver_key
        rule_key     = rule_key
      })
    }
  ]...)

  private_dns_resolver_vnet_links = merge([
    for resolver_key, resolver in local.private_dns_resolver_rulesets : {
      for link_key, link in coalesce(resolver.forwarding_vnet_links, {}) :
      "${resolver_key}/${link_key}" => merge(link, {
        resolver_key = resolver_key
        link_key     = link_key
      })
    }
  ]...)
}

resource "azurerm_private_dns_resolver" "this" {
  for_each = local.private_dns_resolvers

  name                = local.private_dns_resolver_names[each.key]
  location            = coalesce(each.value.location, azurerm_resource_group.this.location)
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  virtual_network_id  = each.value.vnet_key != null ? azurerm_virtual_network.this[each.value.vnet_key].id : each.value.virtual_network_id

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_private_dns_resolver_inbound_endpoint" "this" {
  for_each = local.private_dns_resolver_inbound_endpoints

  name                    = each.value.name != null ? each.value.name : "${local.private_dns_resolver_names[each.value.resolver_key]}-${each.value.ep_key}-inbound"
  private_dns_resolver_id = azurerm_private_dns_resolver.this[each.value.resolver_key].id
  location                = azurerm_private_dns_resolver.this[each.value.resolver_key].location

  ip_configurations {
    subnet_id                    = each.value.subnet_key != null ? local.subnet_ids[each.value.subnet_key] : each.value.subnet_id
    private_ip_allocation_method = each.value.private_ip_address != null ? "Static" : "Dynamic"
    private_ip_address           = each.value.private_ip_address
  }

  tags = merge(
    local.common_tags,
    each.value.tags
  )
}

resource "azurerm_private_dns_resolver_outbound_endpoint" "this" {
  for_each = local.private_dns_resolver_outbound_endpoints

  name                    = each.value.name != null ? each.value.name : "${local.private_dns_resolver_names[each.value.resolver_key]}-${each.value.ep_key}-outbound"
  private_dns_resolver_id = azurerm_private_dns_resolver.this[each.value.resolver_key].id
  location                = azurerm_private_dns_resolver.this[each.value.resolver_key].location
  subnet_id               = each.value.subnet_key != null ? local.subnet_ids[each.value.subnet_key] : each.value.subnet_id

  tags = merge(
    local.common_tags,
    each.value.tags
  )
}

resource "azurerm_private_dns_resolver_dns_forwarding_ruleset" "this" {
  for_each = local.private_dns_resolver_rulesets

  name                = each.value.forwarding_ruleset_name != null ? each.value.forwarding_ruleset_name : lower("${var.project_name}-${each.key}-forwarding-ruleset")
  location            = azurerm_private_dns_resolver.this[each.key].location
  resource_group_name = azurerm_private_dns_resolver.this[each.key].resource_group_name

  private_dns_resolver_outbound_endpoint_ids = [
    for ep_key in keys(each.value.outbound_endpoints) :
    azurerm_private_dns_resolver_outbound_endpoint.this["${each.key}/${ep_key}"].id
  ]

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_private_dns_resolver_forwarding_rule" "this" {
  for_each = local.private_dns_resolver_forwarding_rules

  name                      = coalesce(each.value.name, each.value.rule_key)
  dns_forwarding_ruleset_id = azurerm_private_dns_resolver_dns_forwarding_ruleset.this[each.value.resolver_key].id
  domain_name               = each.value.domain_name
  enabled                   = each.value.enabled

  dynamic "target_dns_servers" {
    for_each = each.value.target_dns_servers
    content {
      ip_address = target_dns_servers.value.ip_address
      port       = target_dns_servers.value.port
    }
  }
}

resource "azurerm_private_dns_resolver_virtual_network_link" "this" {
  for_each = local.private_dns_resolver_vnet_links

  name                      = coalesce(each.value.name, each.value.link_key)
  dns_forwarding_ruleset_id = azurerm_private_dns_resolver_dns_forwarding_ruleset.this[each.value.resolver_key].id
  virtual_network_id        = each.value.vnet_key != null ? azurerm_virtual_network.this[each.value.vnet_key].id : each.value.virtual_network_id
}
