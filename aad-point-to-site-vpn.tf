# Point-to-site VPN with Microsoft Entra ID authentication, hosted on a Virtual WAN hub.
# Entra ID authentication requires the OpenVPN protocol:
# https://learn.microsoft.com/azure/vpn-gateway/point-to-site-about

locals {
  aad_point_to_site_vpns = var.aad_point_to_site_vpns != null ? var.aad_point_to_site_vpns : {}

  aad_point_to_site_vpn_connections = merge([
    for vpn_key, vpn in local.aad_point_to_site_vpns : {
      for conn_key, conn in coalesce(vpn.vnet_connections, {}) :
      "${vpn_key}/${conn_key}" => merge(conn, {
        vpn_key  = vpn_key
        conn_key = conn_key
      })
    }
  ]...)
}

resource "azurerm_virtual_wan" "aad_p2s" {
  for_each = local.aad_point_to_site_vpns

  name                = each.value.virtual_wan_name != null ? each.value.virtual_wan_name : lower("${var.project_name}-${each.key}-aad-p2s-vwan")
  location            = coalesce(each.value.location, azurerm_resource_group.this.location)
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  type                = "Standard"

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_virtual_hub" "aad_p2s" {
  for_each = local.aad_point_to_site_vpns

  name                = each.value.virtual_hub_name != null ? each.value.virtual_hub_name : lower("${var.project_name}-${each.key}-aad-p2s-hub")
  location            = azurerm_virtual_wan.aad_p2s[each.key].location
  resource_group_name = azurerm_virtual_wan.aad_p2s[each.key].resource_group_name
  virtual_wan_id      = azurerm_virtual_wan.aad_p2s[each.key].id
  address_prefix      = each.value.virtual_hub_address_prefix
  sku                 = each.value.virtual_hub_sku

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_virtual_hub_connection" "aad_p2s" {
  for_each = local.aad_point_to_site_vpn_connections

  name                      = each.value.name != null ? each.value.name : lower("${var.project_name}-${each.value.vpn_key}-${each.value.conn_key}-vhub-connection")
  virtual_hub_id            = azurerm_virtual_hub.aad_p2s[each.value.vpn_key].id
  remote_virtual_network_id = each.value.vnet_key != null ? azurerm_virtual_network.this[each.value.vnet_key].id : each.value.virtual_network_id
  internet_security_enabled = each.value.internet_security_enabled
}

resource "azurerm_vpn_server_configuration" "aad_p2s" {
  for_each = local.aad_point_to_site_vpns

  name                     = each.value.vpn_server_configuration_name != null ? each.value.vpn_server_configuration_name : lower("${var.project_name}-${each.key}-aad-p2s-vpn-config")
  location                 = azurerm_virtual_wan.aad_p2s[each.key].location
  resource_group_name      = azurerm_virtual_wan.aad_p2s[each.key].resource_group_name
  vpn_authentication_types = ["AAD"]
  vpn_protocols            = ["OpenVPN"]

  azure_active_directory_authentication {
    tenant   = "https://login.microsoftonline.com/${coalesce(each.value.aad_tenant_id, data.azurerm_client_config.current.tenant_id)}/"
    audience = each.value.aad_audience
    issuer   = "https://sts.windows.net/${coalesce(each.value.aad_tenant_id, data.azurerm_client_config.current.tenant_id)}/"
  }

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_point_to_site_vpn_gateway" "aad_p2s" {
  for_each = local.aad_point_to_site_vpns

  name                        = each.value.name != null ? each.value.name : lower("${var.project_name}-${each.key}-aad-p2s-gateway")
  location                    = azurerm_virtual_wan.aad_p2s[each.key].location
  resource_group_name         = azurerm_virtual_wan.aad_p2s[each.key].resource_group_name
  virtual_hub_id              = azurerm_virtual_hub.aad_p2s[each.key].id
  vpn_server_configuration_id = azurerm_vpn_server_configuration.aad_p2s[each.key].id
  scale_unit                  = each.value.scale_unit
  dns_servers                 = each.value.dns_servers

  connection_configuration {
    name                      = lower("${var.project_name}-${each.key}-aad-p2s-conn")
    internet_security_enabled = each.value.internet_security_enabled

    vpn_client_address_pool {
      address_prefixes = each.value.client_address_pool
    }
  }

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}
