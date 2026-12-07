locals {
  private_dns_zones = var.private_dns_zones != null ? var.private_dns_zones : {}

  # Zones this module creates (name set) versus zones it only references (id set)
  private_dns_zones_created = { for k, v in local.private_dns_zones : k => v if v.id == null }

  # Zone ID per private_dns_zones key. Created zones resolve through their own
  # resource address, so a zone can be created and consumed in the same apply.
  # Other resources select a zone with `private_dns_zone_key`, or pass `private_dns_zone_id` directly.
  private_dns_zone_ids = {
    for k, v in local.private_dns_zones :
    k => v.id != null ? v.id : azurerm_private_dns_zone.this[k].id
  }

  # Links declared on a vnet of this module (var.vnets[*].private_dns_zone_links)
  private_dns_zone_vnet_links_own = merge([
    for vnet_key, vnet in local.vnets : {
      for link_key, link in coalesce(vnet.private_dns_zone_links, {}) :
      "${vnet_key}/${link_key}" => {
        zone_id              = link.private_dns_zone_id
        zone_key             = link.private_dns_zone_id != null ? null : coalesce(link.private_dns_zone_key, link_key)
        name                 = link.name != null ? link.name : lower("${local.vnet_names[vnet_key]}-${link_key}-link")
        vnet_key             = vnet_key
        virtual_network_id   = null
        registration_enabled = link.registration_enabled
        tags                 = link.tags
      }
    }
  ]...)

  # Links to vnets this module does not own, declared on the zone
  private_dns_zone_vnet_links_foreign = merge([
    for zone_key, zone in local.private_dns_zones : {
      for link_key, link in coalesce(zone.vnet_links, {}) :
      "${zone_key}/${link_key}" => {
        zone_id              = null
        zone_key             = zone_key
        name                 = link.name != null ? link.name : lower("${var.project_name}-${var.environment}-${zone_key}-${link_key}-link")
        vnet_key             = link.vnet_key
        virtual_network_id   = link.virtual_network_id
        registration_enabled = link.registration_enabled
        tags                 = link.tags
      }
    }
  ]...)

  private_dns_zone_vnet_links = merge(local.private_dns_zone_vnet_links_own, local.private_dns_zone_vnet_links_foreign)
}

resource "azurerm_private_dns_zone" "this" {
  for_each = local.private_dns_zones_created

  name                = each.value.name
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_private_dns_zone_virtual_network_link" "this" {
  for_each = local.private_dns_zone_vnet_links

  name                 = each.value.name
  private_dns_zone_id  = each.value.zone_id != null ? each.value.zone_id : local.private_dns_zone_ids[each.value.zone_key]
  virtual_network_id   = each.value.vnet_key != null ? azurerm_virtual_network.this[each.value.vnet_key].id : each.value.virtual_network_id
  registration_enabled = each.value.registration_enabled

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}
