locals {
  nat_gateways = var.nat_gateways != null ? var.nat_gateways : {}
}

resource "azurerm_nat_gateway" "this" {
  for_each = local.nat_gateways

  name                = each.value.name != null ? each.value.name : lower("${var.project_name}-${each.key}-nat-gateway-${var.environment}-${local.location_abbreviation}")
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location            = coalesce(each.value.location, azurerm_resource_group.this.location)

  idle_timeout_in_minutes = each.value.idle_timeout_in_minutes
  sku_name                = each.value.sku_name
  zones                   = each.value.zones

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_public_ip" "nat_gateway" {
  for_each = local.nat_gateways

  name                = each.value.name != null ? "${each.value.name}-pip" : lower("${var.project_name}-${each.key}-nat-gateway-pip-${var.environment}-${local.location_abbreviation}")
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location            = coalesce(each.value.location, azurerm_resource_group.this.location)
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = each.value.zones

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_nat_gateway_public_ip_association" "this" {
  for_each = local.nat_gateways

  nat_gateway_id       = azurerm_nat_gateway.this[each.key].id
  public_ip_address_id = azurerm_public_ip.nat_gateway[each.key].id
}

# Subnets outside this module. Subnets declared in var.vnets attach through their own nat_gateway_key.
resource "azurerm_subnet_nat_gateway_association" "external" {
  for_each = merge([
    for nat_key, nat in local.nat_gateways : {
      for idx, subnet_id in coalesce(nat.subnet_ids, []) : "${nat_key}/${idx}" => {
        nat_key   = nat_key
        subnet_id = subnet_id
      }
    }
  ]...)

  subnet_id      = each.value.subnet_id
  nat_gateway_id = azurerm_nat_gateway.this[each.value.nat_key].id
}
