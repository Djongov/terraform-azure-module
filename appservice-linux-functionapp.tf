locals {
  function_apps = var.function_apps != null ? var.function_apps : {}

  # Only apps on Linux plans become azurerm_linux_function_app
  linux_function_apps = {
    for k, v in local.function_apps : k => v
    if local.app_service_plans[v.app_service_plan].os_type == "Linux"
  }

  linux_function_app_system_identity = {
    for k, v in local.linux_function_apps : k => v.identity != null && contains(["SystemAssigned", "SystemAssigned, UserAssigned"], try(v.identity.type, ""))
  }

  # Registry ID per app for the portal link tag (module registry or existing acr_id)
  linux_function_app_registry_ids = {
    for k, v in local.linux_function_apps :
    k => v.application_stack.container_registry_key != null ? local.container_registry_ids[v.application_stack.container_registry_key] : v.application_stack.acr_id
    if v.application_stack.container_registry_key != null || v.application_stack.acr_id != null
  }

  # env var => @Microsoft.KeyVault reference, per app
  function_app_kv_app_settings = {
    for app_name, app in local.linux_function_apps :
    app_name => merge([
      for kv_ref_key, kv_ref in app.app_settings_from_key_vault : merge(
        {
          for envvar, secret_name in kv_ref.app_settings :
          envvar => "@Microsoft.KeyVault(VaultName=${kv_ref.key_vault_key != null ? local.key_vault_names[kv_ref.key_vault_key] : reverse(split("/", trimsuffix(kv_ref.key_vault_id, "/")))[0]};SecretName=${secret_name})"
        },
        {
          for envvar, secret in kv_ref.secrets :
          envvar => format(
            "@Microsoft.KeyVault(VaultName=%s;SecretName=%s%s)",
            kv_ref.key_vault_key != null ? local.key_vault_names[kv_ref.key_vault_key] : reverse(split("/", trimsuffix(kv_ref.key_vault_id, "/")))[0],
            secret.name,
            secret.version != null && secret.version != "" ? ";SecretVersion=${secret.version}" : ""
          )
        }
      )
    ]...)
  }

  function_app_kv_app_settings_role_assignments = {
    for item in flatten([
      for app_name, app in local.linux_function_apps : [
        for kv_ref_key, kv_ref in app.app_settings_from_key_vault : {
          key           = "${app_name}-${kv_ref_key}"
          app_name      = app_name
          key_vault_key = kv_ref.key_vault_key
          key_vault_id  = kv_ref.key_vault_id
        }
      ] if local.linux_function_app_system_identity[app_name]
    ]) : item.key => item
  }

  function_app_diagnostic_settings = merge([
    for app_key, app in local.linux_function_apps : {
      for diag_key, diag in coalesce(app.diagnostic_settings, {}) :
      "${app_key}-${diag_key}" => merge(diag, { function_app = app_key, key = diag_key })
      if diag.log_analytics_workspace_key != null || diag.log_analytics_workspace_id != null || diag.storage_account_id != null || diag.eventhub_authorization_rule_id != null
    }
  ]...)
}

# Existing storage accounts (storage_account_id)
data "azurerm_storage_account" "linux_function_app" {
  for_each = { for k, v in local.linux_function_apps : k => v if v.storage_account_id != null }

  name                = split("/", each.value.storage_account_id)[8]
  resource_group_name = split("/", each.value.storage_account_id)[4]
}

resource "azurerm_linux_function_app" "this" {
  for_each = local.linux_function_apps

  name                = each.value.name != null ? each.value.name : lower("${local.project_short_name}-${coalesce(each.value.key, each.key)}-${var.environment}-${local.location_abbreviation_app_service_plan[each.value.app_service_plan]}")
  location            = azurerm_service_plan.this[each.value.app_service_plan].location
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  service_plan_id     = azurerm_service_plan.this[each.value.app_service_plan].id

  https_only                                     = each.value.https_only
  enabled                                        = each.value.enabled
  ftp_publish_basic_authentication_enabled       = each.value.ftp_publish_basic_authentication_enabled
  webdeploy_publish_basic_authentication_enabled = each.value.webdeploy_publish_basic_authentication_enabled
  public_network_access_enabled                  = each.value.public_network_access_enabled
  builtin_logging_enabled                        = each.value.builtin_logging_enabled
  functions_extension_version                    = each.value.functions_extension_version
  client_certificate_mode                        = each.value.client_certificate_mode
  key_vault_reference_identity_id                = each.value.key_vault_reference_identity_id

  storage_account_name = each.value.storage_account_key != null ? azurerm_storage_account.this[each.value.storage_account_key].name : data.azurerm_storage_account.linux_function_app[each.key].name
  storage_account_access_key = each.value.storage_uses_managed_identity ? null : (
    each.value.storage_account_key != null ? azurerm_storage_account.this[each.value.storage_account_key].primary_access_key : data.azurerm_storage_account.linux_function_app[each.key].primary_access_key
  )
  storage_uses_managed_identity = each.value.storage_uses_managed_identity ? true : null

  # Zip deployment from a local file or a package URL
  zip_deploy_file = each.value.zip_deploy != null ? try(coalesce(each.value.zip_deploy.file_path, each.value.zip_deploy.url), null) : null

  virtual_network_subnet_id = each.value.subnet_key != null ? local.subnet_ids[each.value.subnet_key] : each.value.subnet_id

  app_settings = merge(
    each.value.app_settings,
    each.value.application_stack.continuous_deployment == true ? {
      "DOCKER_ENABLE_CI" = "true"
    } : {},
    local.function_app_kv_app_settings[each.key]
  )

  site_config {
    application_insights_connection_string = (
      each.value.application_insights_key != null ? local.application_insights_connection_strings[each.value.application_insights_key] :
      each.value.application_insights_id != null ? data.azurerm_application_insights.app_service[each.value.application_insights_id].connection_string :
      null
    )
    always_on                               = each.value.site_config.always_on
    worker_count                            = each.value.site_config.worker_count
    ftps_state                              = each.value.site_config.ftps_state
    http2_enabled                           = each.value.site_config.http2_enabled
    health_check_path                       = each.value.site_config.health_check_path
    health_check_eviction_time_in_min       = each.value.site_config.health_check_eviction_time_in_min
    use_32_bit_worker                       = each.value.site_config.use_32_bit_worker
    container_registry_use_managed_identity = each.value.site_config.container_registry_use_managed_identity
    app_command_line                        = each.value.site_config.app_command_line
    websockets_enabled                      = each.value.site_config.websockets_enabled
    ip_restriction_default_action           = each.value.site_config.ip_restriction_default_action != null ? each.value.site_config.ip_restriction_default_action : (each.value.allow_front_door_access_restriction_front_door_id != null ? "Deny" : "Allow")
    scm_ip_restriction_default_action       = each.value.site_config.scm_ip_restriction_default_action
    vnet_route_all_enabled                  = each.value.site_config.vnet_route_all_enabled

    application_stack {
      java_version                = each.value.application_stack.java_version
      node_version                = each.value.application_stack.node_version
      python_version              = each.value.application_stack.python_version
      dotnet_version              = each.value.application_stack.dotnet_version
      powershell_core_version     = each.value.application_stack.powershell_core_version
      use_dotnet_isolated_runtime = each.value.application_stack.use_dotnet_isolated_runtime
      use_custom_runtime          = each.value.application_stack.use_custom_runtime

      dynamic "docker" {
        for_each = each.value.application_stack.docker_image_name != null ? [each.value.application_stack.docker_image_name] : []

        content {
          image_name = split(":", docker.value)[0]
          image_tag  = try(split(":", docker.value)[1], "latest")
          registry_url = each.value.application_stack.docker_registry_url != null ? each.value.application_stack.docker_registry_url : (
            each.value.application_stack.container_registry_key != null
            ? "https://${azurerm_container_registry.this[each.value.application_stack.container_registry_key].login_server}"
            : null
          )
        }
      }
    }

    dynamic "app_service_logs" {
      for_each = each.value.site_config.app_service_logs != null ? [each.value.site_config.app_service_logs] : []

      content {
        disk_quota_mb         = app_service_logs.value.disk_quota_mb
        retention_period_days = app_service_logs.value.retention_period_days
      }
    }

    # Front Door only: allows the AzureFrontDoor.Backend service tag carrying this Front Door's ID
    dynamic "ip_restriction" {
      for_each = each.value.allow_front_door_access_restriction_front_door_id != null ? [1] : []

      content {
        action      = "Allow"
        name        = "Allow Front Door"
        priority    = 100
        service_tag = "AzureFrontDoor.Backend"
        headers = [
          {
            x_azure_fdid      = [each.value.allow_front_door_access_restriction_front_door_id]
            x_fd_health_probe = []
            x_forwarded_for   = []
            x_forwarded_host  = []
          }
        ]
      }
    }

    dynamic "ip_restriction" {
      for_each = coalesce(each.value.custom_ip_restrictions, [])

      content {
        name                      = ip_restriction.value.name
        action                    = ip_restriction.value.action
        priority                  = ip_restriction.value.priority
        description               = ip_restriction.value.description
        ip_address                = ip_restriction.value.ip_address
        service_tag               = ip_restriction.value.service_tag
        headers                   = coalesce(ip_restriction.value.headers, [])
        virtual_network_subnet_id = ip_restriction.value.virtual_network_subnet_id
      }
    }

    dynamic "cors" {
      for_each = each.value.site_config.cors != null ? [each.value.site_config.cors] : []

      content {
        allowed_origins     = cors.value.allowed_origins
        support_credentials = cors.value.support_credentials
      }
    }
  }

  dynamic "sticky_settings" {
    for_each = each.value.sticky_settings != null ? [each.value.sticky_settings] : []

    content {
      app_setting_names       = sticky_settings.value.app_setting_names
      connection_string_names = sticky_settings.value.connection_string_names
    }
  }

  dynamic "identity" {
    for_each = each.value.identity != null ? [each.value.identity] : []

    content {
      type         = identity.value.type
      identity_ids = identity.value.identity_ids
    }
  }

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {}),
    # Portal link to the Application Insights resource
    each.value.application_insights_key != null || each.value.application_insights_id != null ? {
      "hidden-link: /app-insights-resource-id" = each.value.application_insights_key != null ? local.application_insights_ids[each.value.application_insights_key] : each.value.application_insights_id
    } : {},
    {
      "hardened"  = each.value.allow_front_door_access_restriction_front_door_id != null || !each.value.public_network_access_enabled ? "true" : "false"
      "frontdoor" = each.value.allow_front_door_access_restriction_front_door_id != null ? "true" : "false"
    },
    # Portal link to the image's registry; only the subscription is needed
    each.value.application_stack.continuous_deployment == true && contains(keys(local.linux_function_app_registry_ids), each.key) ? {
      "hidden-link: acrResourceId" = jsonencode({ subscriptionId = split("/", local.linux_function_app_registry_ids[each.key])[2] })
    } : {}
  )
}

# Key Vault Secrets User for app settings that reference key vault secrets
resource "azurerm_role_assignment" "function_app_kv_app_settings_access" {
  for_each = local.function_app_kv_app_settings_role_assignments

  scope                = each.value.key_vault_key != null ? local.key_vault_ids[each.value.key_vault_key] : each.value.key_vault_id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_linux_function_app.this[each.value.app_name].identity[0].principal_id
  description          = "Key vault references in the app settings of function app ${azurerm_linux_function_app.this[each.value.app_name].name}"
}

resource "azurerm_app_service_source_control" "function_app" {
  for_each = { for k, v in local.linux_function_apps : k => v if v.source_control != null }

  app_id                 = azurerm_linux_function_app.this[each.key].id
  repo_url               = each.value.source_control.repo_url
  branch                 = each.value.source_control.branch
  use_manual_integration = each.value.source_control.use_manual_integration

  lifecycle {
    ignore_changes = [github_action_configuration]
  }
}

resource "azurerm_monitor_diagnostic_setting" "linux_function_app" {
  for_each = local.function_app_diagnostic_settings

  name               = each.value.name != null ? each.value.name : "${azurerm_linux_function_app.this[each.value.function_app].name}-${each.value.key}-diagnostic"
  target_resource_id = azurerm_linux_function_app.this[each.value.function_app].id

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
