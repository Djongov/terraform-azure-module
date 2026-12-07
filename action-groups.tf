locals {
  action_groups = var.action_groups != null ? var.action_groups : {}

  # Action group ID per key; alerts reference a group with `action_group_keys`
  action_group_ids = { for k, v in azurerm_monitor_action_group.this : k => v.id }
}

resource "azurerm_monitor_action_group" "this" {
  for_each = local.action_groups

  name                = each.value.name != null ? each.value.name : lower("${local.project_short_name}-${each.key}-actiongroup-${substr(var.environment, 0, 3)}-${local.location_abbreviation}")
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location            = each.value.location
  enabled             = each.value.enabled
  # Azure caps the short name (shown in SMS and email notifications) at 12 characters
  short_name = each.value.short_name != null ? each.value.short_name : trim(substr(lower("${each.key}-ag-${substr(var.environment, 0, 3)}-${local.location_abbreviation}"), 0, 12), "-")

  dynamic "email_receiver" {
    for_each = each.value.email_recipients
    content {
      name                    = email_receiver.value.name
      email_address           = email_receiver.value.email_address
      use_common_alert_schema = email_receiver.value.use_common_alert_schema
    }
  }

  dynamic "sms_receiver" {
    for_each = each.value.sms_recipients
    content {
      name         = sms_receiver.value.name
      country_code = sms_receiver.value.country_code
      phone_number = sms_receiver.value.phone_number
    }
  }

  dynamic "webhook_receiver" {
    for_each = each.value.webhook_receivers
    content {
      name                    = webhook_receiver.value.name
      service_uri             = webhook_receiver.value.service_uri
      use_common_alert_schema = webhook_receiver.value.use_common_alert_schema
    }
  }

  dynamic "arm_role_receiver" {
    for_each = each.value.arm_role_receivers
    content {
      name                    = arm_role_receiver.value.name
      role_id                 = arm_role_receiver.value.role_id
      use_common_alert_schema = arm_role_receiver.value.use_common_alert_schema
    }
  }

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}
