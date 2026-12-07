locals {
  managed_grafana = var.managed_grafana != null ? var.managed_grafana : {}

  managed_grafana_diagnostic_settings = merge([
    for grafana_key, grafana in local.managed_grafana : {
      for diag_key, diag in coalesce(grafana.diagnostic_settings, {}) :
      "${grafana_key}/${diag_key}" => merge(diag, {
        grafana_key = grafana_key
        diag_key    = diag_key
      })
      # Filter on caller-supplied fields only, so the keys are known at plan time
      if diag.log_analytics_workspace_key != null || diag.log_analytics_workspace_id != null || diag.storage_account_id != null || diag.eventhub_authorization_rule_id != null
    }
  ]...)

  managed_grafana_role_assignments = merge([
    for grafana_key, grafana in local.managed_grafana : merge([
      for kind in ["users", "groups", "service_principals"] : merge([
        for principal, roles in coalesce(try(grafana.iam[kind], null), {}) : {
          for role in toset(roles) :
          "${grafana_key}/${kind}/${principal}/${role}" => {
            grafana_key = grafana_key
            kind        = kind
            principal   = principal
            role        = role
          }
        }
      ]...)
    ]...)
  ]...)

  # Built-in roles granted to each Grafana system-assigned identity on the current subscription.
  # Monitoring Reader covers control-plane reads; Grafana's PromQL queries hit the Azure
  # Monitor workspace data plane and need Monitoring Data Reader explicitly.
  managed_grafana_monitoring_roles = merge([
    for grafana_key, grafana in local.managed_grafana : {
      for role in ["Monitoring Reader", "Monitoring Data Reader"] :
      "${grafana_key}/${role}" => { grafana_key = grafana_key, role = role }
    }
    if grafana.subscription_monitoring_reader_enabled
  ]...)
}

resource "azurerm_dashboard_grafana" "this" {
  for_each = local.managed_grafana

  # Azure caps Grafana workspace names at 23 characters, so the default name derives from
  # project_short_name and the key, truncated to keep 20 + "-gf" inside the cap.
  # Set `name` on the entry to override.
  name = each.value.name != null ? each.value.name : format(
    "%s-gf",
    trim(substr(replace(lower("${local.project_short_name}-${each.key}"), "/[^a-z0-9-]/", ""), 0, 20), "-")
  )
  resource_group_name                    = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location                               = coalesce(each.value.location, azurerm_resource_group.this.location)
  grafana_major_version                  = each.value.grafana_major_version
  sku                                    = each.value.sku
  api_key_enabled                        = each.value.api_key_enabled
  deterministic_outbound_ip_enabled      = each.value.deterministic_outbound_ip_enabled
  public_network_access_enabled          = each.value.public_network_access_enabled
  zone_redundancy_enabled                = each.value.zone_redundancy_enabled
  auto_generated_domain_name_label_scope = each.value.auto_generated_domain_name_label_scope

  dynamic "azure_monitor_workspace_integrations" {
    for_each = concat(
      [for k in each.value.azure_monitor_workspace_keys : local.azure_monitor_workspace_ids[k]],
      each.value.azure_monitor_workspace_ids
    )
    content {
      resource_id = azure_monitor_workspace_integrations.value
    }
  }

  dynamic "smtp" {
    for_each = each.value.smtp != null ? [each.value.smtp] : []
    content {
      enabled                   = smtp.value.enabled
      from_address              = smtp.value.from_address
      from_name                 = smtp.value.from_name
      host                      = smtp.value.host
      start_tls_policy          = smtp.value.start_tls_policy
      user                      = smtp.value.user
      verification_skip_enabled = smtp.value.verification_skip_enabled
      password                  = data.azurerm_key_vault_secret.managed_grafana_smtp_password[each.key].value
    }
  }

  identity {
    type         = each.value.identity.type
    identity_ids = each.value.identity.identity_ids
  }

  # Known provider issue (hashicorp/terraform-provider-azurerm#30527): updates are
  # read-modify-write, and Azure never returns the SMTP password on read. While smtp is
  # configured, an update that does not also change an smtp field can re-send a
  # password-less SMTP block, which Azure rejects with InvalidConfigurationForSMTP.
  # If you hit it, change an smtp field in the same apply.
  #
  # Do not work around it with ignore_changes on azure_monitor_workspace_integrations:
  # that silently hides workspace links added or removed in configuration.

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

data "azurerm_key_vault_secret" "managed_grafana_smtp_password" {
  for_each = { for k, v in local.managed_grafana : k => v if v.smtp != null }

  name         = each.value.smtp.password.secret_name
  key_vault_id = each.value.smtp.password.key_vault_key != null ? local.key_vault_ids[each.value.smtp.password.key_vault_key] : each.value.smtp.password.key_vault_id
}

resource "azurerm_role_assignment" "managed_grafana_monitoring" {
  for_each = local.managed_grafana_monitoring_roles

  scope                = "/subscriptions/${data.azurerm_client_config.current.subscription_id}"
  role_definition_name = each.value.role
  principal_id         = azurerm_dashboard_grafana.this[each.value.grafana_key].identity[0].principal_id
}

resource "azurerm_role_assignment" "managed_grafana" {
  for_each = local.managed_grafana_role_assignments

  scope                = azurerm_dashboard_grafana.this[each.value.grafana_key].id
  role_definition_name = each.value.role
  principal_id         = local.principal_object_ids["${each.value.kind}/${each.value.principal}"]
}

resource "azurerm_monitor_diagnostic_setting" "managed_grafana" {
  # Only when a non-audit category is enabled; an empty diagnostic setting is rejected by Azure
  for_each = { for k, v in local.managed_grafana_diagnostic_settings : k => v if try(v.log_categories.AllMetrics, false) == true }

  name               = each.value.name != null ? each.value.name : "${azurerm_dashboard_grafana.this[each.value.grafana_key].name}-${each.value.diag_key}-diagnostic"
  target_resource_id = azurerm_dashboard_grafana.this[each.value.grafana_key].id

  log_analytics_workspace_id     = each.value.log_analytics_workspace_key != null ? local.log_analytics_workspace_ids[each.value.log_analytics_workspace_key] : each.value.log_analytics_workspace_id
  storage_account_id             = each.value.storage_account_id
  eventhub_name                  = each.value.eventhub_namespace
  eventhub_authorization_rule_id = each.value.eventhub_authorization_rule_id

  enabled_metric {
    category = "AllMetrics"
  }
}

# Azure does not allow mixing category and category_group in the same diagnostic setting,
# so the audit category group lives in a separate resource.
resource "azurerm_monitor_diagnostic_setting" "managed_grafana_audit" {
  for_each = { for k, v in local.managed_grafana_diagnostic_settings : k => v if try(v.log_categories.Audit, false) == true }

  name               = each.value.name != null ? "${each.value.name}-audit" : "${azurerm_dashboard_grafana.this[each.value.grafana_key].name}-${each.value.diag_key}-audit-diagnostic"
  target_resource_id = azurerm_dashboard_grafana.this[each.value.grafana_key].id

  log_analytics_workspace_id     = each.value.log_analytics_workspace_key != null ? local.log_analytics_workspace_ids[each.value.log_analytics_workspace_key] : each.value.log_analytics_workspace_id
  storage_account_id             = each.value.storage_account_id
  eventhub_name                  = each.value.eventhub_namespace
  eventhub_authorization_rule_id = each.value.eventhub_authorization_rule_id

  enabled_log {
    category_group = "audit"
  }
}
