locals {
  email_communication_services = var.email_communication_services != null ? var.email_communication_services : {}

  # Domains keyed "<email_communication_service>/<domain>"
  email_communication_service_domains = merge([
    for ecs_key, ecs in local.email_communication_services : {
      for d_key, d in coalesce(ecs.domains, {}) :
      "${ecs_key}/${d_key}" => merge(d, { ecs_key = ecs_key, d_key = d_key })
    }
  ]...)

  # Sender usernames keyed "<email_communication_service>/<domain>/<username>"
  email_communication_service_sender_usernames = merge([
    for d_full_key, d in local.email_communication_service_domains : {
      for su_key, su in coalesce(d.sender_usernames, {}) :
      "${d_full_key}/${su_key}" => merge(su, { domain_full_key = d_full_key, su_key = su_key })
    }
  ]...)

  # Domains linked to a communication service
  email_communication_service_domain_associations = {
    for k, d in local.email_communication_service_domains : k => d
    if d.communication_service_key != null || d.communication_service_id != null
  }
}

resource "azurerm_email_communication_service" "this" {
  for_each = local.email_communication_services

  name                = each.value.name != null ? each.value.name : lower("${local.project_short_name}-${each.key}-${var.environment}-email-comm-service")
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  data_location       = each.value.data_location

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_email_communication_service_domain" "this" {
  for_each = local.email_communication_service_domains

  # Azure-managed domains must be named "AzureManagedDomain"
  name             = each.value.domain_management == "AzureManaged" ? "AzureManagedDomain" : (each.value.name != null ? each.value.name : each.value.d_key)
  email_service_id = azurerm_email_communication_service.this[each.value.ecs_key].id

  domain_management                = each.value.domain_management
  user_engagement_tracking_enabled = each.value.user_engagement_tracking_enabled

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_email_communication_service_domain_sender_username" "this" {
  for_each = local.email_communication_service_sender_usernames

  name                    = each.value.name != null ? each.value.name : each.value.su_key
  email_service_domain_id = azurerm_email_communication_service_domain.this[each.value.domain_full_key].id
  display_name            = each.value.display_name
}

# Customer-managed domains must be verified (DNS records from the
# email_communication_service_domain_verification output) before they can be linked
resource "azurerm_communication_service_email_domain_association" "this" {
  for_each = local.email_communication_service_domain_associations

  communication_service_id = each.value.communication_service_key != null ? azurerm_communication_service.this[each.value.communication_service_key].id : each.value.communication_service_id
  email_service_domain_id  = azurerm_email_communication_service_domain.this[each.key].id
}
