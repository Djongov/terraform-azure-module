locals {
  logic_apps = var.logic_apps != null ? var.logic_apps : {}

  logic_app_resource_group_names = { for k, v in local.logic_apps : k => coalesce(v.resource_group_name, azurerm_resource_group.this.name) }
  logic_app_locations            = { for k, v in local.logic_apps : k => coalesce(v.location, azurerm_resource_group.this.location) }

  # Workflows defined by an exported definition file
  logic_apps_with_definitions = {
    for app_name, app in local.logic_apps :
    app_name => jsondecode(file(app.file)).properties.definition
    if app.file != null && app.file != ""
  }

  # "<app>.<trigger>" => trigger body
  logic_app_trigger_map = merge([
    for app_name, definition in local.logic_apps_with_definitions : {
      for trigger_name, trigger_body in try(definition.triggers, {}) : "${app_name}.${trigger_name}" => {
        app_name     = app_name
        trigger_name = trigger_name
        content      = trigger_body
      }
    }
  ]...)

  # "<app>.<action>" => action body
  logic_app_action_map = merge([
    for app_name, definition in local.logic_apps_with_definitions : {
      for action_name, action_body in try(definition.actions, {}) : "${app_name}.${action_name}" => {
        app_name    = app_name
        action_name = action_name
        content     = action_body
      }
    }
  ]...)
}

resource "azurerm_logic_app_workflow" "this" {
  for_each = local.logic_apps

  name                = each.value.name != null ? each.value.name : "${var.project_name}-${each.key}-logicapp"
  location            = local.logic_app_locations[each.key]
  resource_group_name = local.logic_app_resource_group_names[each.key]
  enabled             = each.value.enabled

  # Binds the workflow's $connections parameter to existing API connections
  parameters = length(coalesce(each.value.api_connections, {})) > 0 ? {
    "$connections" = jsonencode({
      for key, conn in each.value.api_connections : key => {
        # connectionId/connectionName point at the API connection resource (named by the map key);
        # id points at the managed API type, so a connection "office365-2" still resolves to "office365"
        connectionId   = "/subscriptions/${data.azurerm_client_config.current.subscription_id}/resourceGroups/${coalesce(conn.connection_resource_group, local.logic_app_resource_group_names[each.key])}/providers/Microsoft.Web/connections/${coalesce(conn.connection_name, key)}"
        connectionName = coalesce(conn.connection_name, key)
        id             = "/subscriptions/${data.azurerm_client_config.current.subscription_id}/providers/Microsoft.Web/locations/${lower(replace(local.logic_app_locations[each.key], " ", ""))}/managedApis/${coalesce(conn.managed_api, key)}"

        # Only emitted when configured: unset attributes serialised as nulls are dropped by Azure
        # and would show as a change on every plan
        connectionProperties = try(conn.connection_properties.authentication.type, null) != null ? {
          authentication = {
            type = conn.connection_properties.authentication.type
          }
        } : {}
      }
    })
  } : {}

  workflow_parameters = length(coalesce(each.value.api_connections, {})) > 0 ? {
    "$connections" = jsonencode({
      defaultValue = {}
      type         = "Object"
    })
  } : {}

  dynamic "identity" {
    for_each = each.value.identity != null ? [each.value.identity] : []

    content {
      type         = identity.value.type
      identity_ids = identity.value.identity_ids
    }
  }

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}

resource "azurerm_logic_app_trigger_recurrence" "this" {
  for_each = { for k, v in local.logic_apps : k => v if v.recurrence_trigger != null }

  name         = each.value.recurrence_trigger.name
  logic_app_id = azurerm_logic_app_workflow.this[each.key].id
  frequency    = each.value.recurrence_trigger.frequency
  interval     = each.value.recurrence_trigger.interval
  start_time   = each.value.recurrence_trigger.start_time
  time_zone    = each.value.recurrence_trigger.time_zone

  dynamic "schedule" {
    for_each = each.value.recurrence_trigger.at_these_minutes != null || each.value.recurrence_trigger.at_these_hours != null || each.value.recurrence_trigger.on_these_days != null ? [1] : []

    content {
      at_these_minutes = each.value.recurrence_trigger.at_these_minutes
      at_these_hours   = each.value.recurrence_trigger.at_these_hours
      on_these_days    = each.value.recurrence_trigger.on_these_days
    }
  }
}

# Triggers and actions from the definition file
resource "azurerm_logic_app_trigger_custom" "this" {
  for_each = local.logic_app_trigger_map

  name         = each.value.trigger_name
  logic_app_id = azurerm_logic_app_workflow.this[each.value.app_name].id
  body         = jsonencode(each.value.content)
}

resource "azurerm_logic_app_action_custom" "actions" {
  for_each = local.logic_app_action_map

  name         = each.value.action_name
  logic_app_id = azurerm_logic_app_workflow.this[each.value.app_name].id
  body         = jsonencode(each.value.content)
}
