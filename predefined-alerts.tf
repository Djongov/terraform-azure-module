# Predefined, subscription-wide alerts that a caller switches on by type:
#
#   predefined_alerts = {
#     service_health   = { action_group_keys = ["ops"] }
#     resource_deleted = { action_group_keys = ["ops"], log_analytics_workspace_key = "main" }
#   }
#
# The alert definitions live here, not in the caller. Per alert the caller picks only
# where to send it and the few overrides in var.predefined_alerts.
#
# All of these alerts are scoped to the whole subscription. Enable them from ONE
# deployment per subscription, or every notification arrives twice.
#
# Activity log alerts match a single exact operation name (no wildcards), so
# "anything was deleted" cannot be one. That alert is a log query over the
# AzureActivity table instead. Exporting the subscription activity log to that
# workspace (a subscription diagnostic setting) is NOT done by this module.

locals {
  predefined_alerts = {
    for k, v in(var.predefined_alerts != null ? var.predefined_alerts : {}) :
    k => merge(v, { type = coalesce(v.type, k) })
  }

  predefined_alert_subscription_id = "/subscriptions/${data.azurerm_client_config.current.subscription_id}"

  # Local action group keys and external IDs, merged into one list per alert.
  predefined_alert_action_group_ids = {
    for k, a in local.predefined_alerts : k => distinct(concat(
      [for g in a.action_group_keys : azurerm_monitor_action_group.this[g].id],
      a.action_group_ids
    ))
  }

  # Catalog of the activity-log based alerts. `criteria` maps 1:1 onto the
  # resource's criteria block; null sub-blocks are omitted.
  predefined_activity_log_alert_catalog = {
    service_health = {
      description = "Azure service incidents, planned maintenance and security advisories affecting this subscription."
      criteria = {
        category       = "ServiceHealth"
        resource_type  = null
        status         = null
        service_health = { events = ["Incident", "Maintenance", "Security", "ActionRequired"] }
        # locations come from service_health_regions (null = all regions)
        resource_health = null
      }
    }

    resource_health = {
      description = "A resource in this subscription became Degraded or Unavailable for a platform reason."
      criteria = {
        category       = "ResourceHealth"
        resource_type  = null
        status         = null
        service_health = null
        resource_health = {
          current  = ["Degraded", "Unavailable"]
          previous = ["Available", "Degraded", "Unavailable", "Unknown"]
          # UserInitiated is left out so that stopping or restarting a resource
          # yourself does not notify anyone.
          reason = ["PlatformInitiated", "Unknown"]
        }
      }
    }

    role_assignment_changed = {
      description = "A role assignment was created or removed in this subscription."
      criteria = {
        category = "Administrative"
        # Filtering on resource_type instead of operation_name matches both
        # .../roleAssignments/write and .../roleAssignments/delete.
        resource_type = "Microsoft.Authorization/roleAssignments"
        # Every operation also logs a "Started" event. Without this filter,
        # each change would send two notifications.
        status          = "Succeeded"
        service_health  = null
        resource_health = null
      }
    }
  }

  predefined_activity_log_alerts = {
    for k, a in local.predefined_alerts : k => merge(a, local.predefined_activity_log_alert_catalog[a.type])
    if contains(keys(local.predefined_activity_log_alert_catalog), a.type)
  }

  # resource_deleted: the one log-query based alert.
  predefined_resource_deleted_alerts = {
    for k, a in local.predefined_alerts : k => merge(a, {
      workspace_id = a.log_analytics_workspace_key != null ? local.log_analytics_workspace_ids[a.log_analytics_workspace_key] : a.log_analytics_workspace_id
    })
    if a.type == "resource_deleted"
  }
}

resource "azurerm_monitor_activity_log_alert" "predefined" {
  for_each = local.predefined_activity_log_alerts

  name                = each.value.name != null ? each.value.name : lower("${local.project_short_name}-${replace(each.key, "_", "-")}-${var.environment}-${local.location_abbreviation}")
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location            = "global"
  scopes              = [local.predefined_alert_subscription_id]
  description         = each.value.description
  enabled             = each.value.enabled

  criteria {
    category      = each.value.criteria.category
    resource_type = each.value.criteria.resource_type
    status        = each.value.criteria.status

    dynamic "service_health" {
      for_each = each.value.criteria.service_health != null ? [each.value.criteria.service_health] : []
      content {
        events    = service_health.value.events
        locations = each.value.service_health_regions
      }
    }

    dynamic "resource_health" {
      for_each = each.value.criteria.resource_health != null ? [each.value.criteria.resource_health] : []
      content {
        current  = resource_health.value.current
        previous = resource_health.value.previous
        reason   = resource_health.value.reason
      }
    }
  }

  dynamic "action" {
    for_each = local.predefined_alert_action_group_ids[each.key]
    content {
      action_group_id = action.value
    }
  }

  tags = local.common_tags
}

resource "azurerm_monitor_scheduled_query_rules_alert_v2" "predefined_resource_deleted" {
  for_each = local.predefined_resource_deleted_alerts

  name                = each.value.name != null ? each.value.name : lower("${local.project_short_name}-${replace(each.key, "_", "-")}-${var.environment}-${local.location_abbreviation}")
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location            = coalesce(each.value.location, azurerm_resource_group.this.location)
  description         = "A resource in subscription ${data.azurerm_client_config.current.subscription_id} was deleted."
  enabled             = each.value.enabled
  severity            = each.value.severity

  # The query looks back 1 hour but keeps only rows ingested in the last 5
  # minutes. Activity log rows can arrive in the workspace minutes after they
  # happened. If the alert filtered on a 5-minute TimeGenerated window, late
  # rows would fall between runs and be missed. Filtering on ingestion_time()
  # instead means each row is counted by exactly one run.
  evaluation_frequency = "PT5M"
  window_duration      = "PT1H"
  scopes               = [each.value.workspace_id]

  criteria {
    query = <<-KQL
      AzureActivity
      | where ingestion_time() > ago(5m)
      | where SubscriptionId =~ "${data.azurerm_client_config.current.subscription_id}"
      | where CategoryValue == "Administrative" and ActivityStatusValue == "Success"
      | where OperationNameValue endswith "/DELETE"
      | where Caller !in~ (dynamic(${jsonencode(each.value.excluded_callers)}))
      | project TimeGenerated, Caller, OperationNameValue, ResourceGroup, _ResourceId
    KQL

    time_aggregation_method = "Count"
    operator                = "GreaterThan"
    threshold               = 0

    failing_periods {
      minimum_failing_periods_to_trigger_alert = 1
      number_of_evaluation_periods             = 1
    }
  }

  action {
    action_groups = local.predefined_alert_action_group_ids[each.key]
  }

  # Every deletion is its own event, so there is nothing to auto-resolve.
  auto_mitigation_enabled = false

  tags = local.common_tags
}
