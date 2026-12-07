locals {
  web_apps = var.web_apps != null ? var.web_apps : {}

  # Only apps on Linux plans become azurerm_linux_web_app
  linux_web_apps = {
    for k, v in local.web_apps : k => v
    if local.app_service_plans[v.app_service_plan].os_type == "Linux"
  }

  linux_web_app_system_identity = {
    for k, v in local.linux_web_apps : k => v.identity != null && contains(["SystemAssigned", "SystemAssigned, UserAssigned"], try(v.identity.type, ""))
  }

  linux_web_apps_github = {
    for k, v in local.linux_web_apps : k => v
    if v.source_control != null && try(v.source_control.type, null) == "GitHub"
  }

  # ---------------- Container registry ----------------
  # Apps whose image registry is known: a registry from this module (container_registry_key) or an existing one (acr_id).
  # for_each filters test the caller's keys/IDs; the module registry's ID is only known after apply.
  linux_web_apps_with_registry = {
    for k, v in local.linux_web_apps : k => v
    if v.application_stack.container_registry_key != null || v.application_stack.acr_id != null
  }

  linux_web_app_registry_ids = {
    for k, v in local.linux_web_apps_with_registry :
    k => v.application_stack.container_registry_key != null ? local.container_registry_ids[v.application_stack.container_registry_key] : v.application_stack.acr_id
  }

  # Webhooks can only be created in the registry's subscription: skipped when acr_location marks a registry elsewhere
  linux_web_apps_with_webhook = {
    for k, v in local.linux_web_apps_with_registry : k => v
    if v.application_stack.continuous_deployment == true && (v.application_stack.container_registry_key != null || v.application_stack.acr_location == null)
  }

  # Existing registries read back for their location
  linux_web_apps_with_existing_registry_webhook = {
    for k, v in local.linux_web_apps_with_webhook : k => v if v.application_stack.container_registry_key == null
  }

  # ---------------- Application Insights ----------------
  app_service_existing_application_insights_ids = toset(compact(concat(
    [for v in values(local.web_apps) : v.application_insights_id],
    [for v in values(local.function_apps) : v.application_insights_id],
  )))

  # ---------------- Diagnostic settings ----------------
  app_service_webapp_diagnostic_settings = merge([
    for web_app_key, web_app_value in local.linux_web_apps : {
      for diag_key, diag in coalesce(web_app_value.diagnostic_settings, {}) :
      "${web_app_key}-${diag_key}" => {
        web_app                        = web_app_key
        key                            = diag_key
        name                           = diag.name
        log_analytics_workspace_key    = diag.log_analytics_workspace_key
        log_analytics_workspace_id     = diag.log_analytics_workspace_id
        storage_account_id             = diag.storage_account_id
        eventhub_namespace             = diag.eventhub_namespace
        eventhub_authorization_rule_id = diag.eventhub_authorization_rule_id
        log_categories                 = diag.log_categories
      }
      if diag.log_analytics_workspace_key != null || diag.log_analytics_workspace_id != null || diag.storage_account_id != null || diag.eventhub_authorization_rule_id != null
    }
  ]...)

  # ---------------- Certificates and custom domains ----------------
  webapp_ssl_certificate_locations = try(var.webapp_ssl_certificates.locations, null) != null ? var.webapp_ssl_certificates.locations : {}

  # "<location>.<certificate key>" => certificate settings
  key_vault_certificates = merge([
    for location, certs in local.webapp_ssl_certificate_locations : {
      for cert_key, cert in certs : "${location}.${cert_key}" => {
        location         = location
        key              = cert_key
        name             = cert.name
        secret_name      = cert.secret_name
        certificate_name = cert.certificate_name
        key_vault_id     = cert.key_vault_key != null ? local.key_vault_ids[cert.key_vault_key] : cert.key_vault_id
        tags             = cert.tags
      }
    }
  ]...)

  # Certificate key => full keys, for custom domains that only give the certificate key
  key_vault_certificate_keys_by_name = { for k, v in local.key_vault_certificates : v.key => k... }

  linux_web_apps_with_domains = flatten([
    for k, v in local.linux_web_apps : [
      for domain, settings in coalesce(v.custom_domains, {}) : {
        app_key                         = k
        app_service_plan                = v.app_service_plan
        domain                          = domain
        key_vault_certificate           = settings.key_vault_certificate
        app_service_managed_certificate = settings.app_service_managed_certificate == true
        # Resolve the certificate: an explicit "<location>.<key>", else the certificate in the app's location, else the only one with that key
        certificate_full_key = settings.key_vault_certificate == null ? null : (
          contains(keys(local.key_vault_certificates), settings.key_vault_certificate) ? settings.key_vault_certificate : (
            contains(keys(local.key_vault_certificates), "${local.app_service_plan_locations[v.app_service_plan]}.${settings.key_vault_certificate}")
            ? "${local.app_service_plan_locations[v.app_service_plan]}.${settings.key_vault_certificate}"
            : try(local.key_vault_certificate_keys_by_name[settings.key_vault_certificate][0], null)
          )
        )
      }
    ]
  ])

  linux_web_apps_with_key_vault_certificates = [
    for item in local.linux_web_apps_with_domains : merge(item, {
      secret_name      = local.key_vault_certificates[item.certificate_full_key].secret_name
      certificate_name = local.key_vault_certificates[item.certificate_full_key].certificate_name
    })
    if !item.app_service_managed_certificate && item.certificate_full_key != null
  ]

  # ---------------- Key vault references ----------------
  app_settings_from_kv_resolved = {
    for app_name, app in local.linux_web_apps :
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
            # Version-less references float to the latest version
            secret.version != null && secret.version != "" ? ";SecretVersion=${secret.version}" : ""
          )
        }
      )
    ]...)
  }

  # Key Vault Secrets User for the app's SystemAssigned identity, one per app_settings_from_key_vault entry
  webapp_kv_app_settings_role_assignments = {
    for item in flatten([
      for app_name, app in local.linux_web_apps : [
        for kv_ref_key, kv_ref in app.app_settings_from_key_vault : {
          key           = "${app_name}-${kv_ref_key}"
          app_name      = app_name
          key_vault_key = kv_ref.key_vault_key
          key_vault_id  = kv_ref.key_vault_id
        }
      ] if local.linux_web_app_system_identity[app_name]
    ]) : item.key => item
  }

  # ---------------- Source control ----------------
  linux_web_apps_with_source_control_token = {
    for k, v in local.linux_web_apps : k => v if try(v.source_control.token, null) != null
  }

  # GitHub Actions code_configuration derived from application_stack
  webapp_github_code_config = {
    for app_name, app in local.linux_web_apps :
    app_name => (
      app.application_stack.node_version != null ? {
        runtime_stack   = "node"
        runtime_version = app.application_stack.node_version
        } : app.application_stack.python_version != null ? {
        runtime_stack   = "python"
        runtime_version = app.application_stack.python_version
        } : app.application_stack.dotnet_version != null ? {
        runtime_stack   = "dotnetcore"
        runtime_version = app.application_stack.dotnet_version
        } : app.application_stack.dotnet_core_version != null ? {
        runtime_stack   = "dotnetcore"
        runtime_version = app.application_stack.dotnet_core_version
        } : app.application_stack.java_version != null ? {
        runtime_stack   = "spring"
        runtime_version = app.application_stack.java_version
      } : null
    )
  }
}

# Existing Application Insights resources referenced by web/function apps (application_insights_id)
data "azurerm_application_insights" "app_service" {
  for_each = local.app_service_existing_application_insights_ids

  name                = split("/", each.value)[8]
  resource_group_name = split("/", each.value)[4]
}

# Existing registries (acr_id) used for continuous deployment, read for their location
data "azurerm_container_registry" "linux_webapp_acr" {
  for_each = local.linux_web_apps_with_existing_registry_webhook

  name                = split("/", each.value.application_stack.acr_id)[8]
  resource_group_name = split("/", each.value.application_stack.acr_id)[4]
}

# ===================== Linux Web App =====================
resource "azurerm_linux_web_app" "this" {
  for_each = local.linux_web_apps

  # Overriding the name is meant for imports and special cases
  name = each.value.name != null ? each.value.name : lower("${local.project_short_name}-${coalesce(each.value.key, each.key)}-${var.environment}-${local.location_abbreviation_app_service_plan[each.value.app_service_plan]}")
  # The app must live in its plan's location, which may differ from the resource group's
  location            = azurerm_service_plan.this[each.value.app_service_plan].location
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  service_plan_id     = azurerm_service_plan.this[each.value.app_service_plan].id

  https_only                               = each.value.https_only
  enabled                                  = each.value.enabled
  client_affinity_enabled                  = each.value.client_affinity_enabled
  ftp_publish_basic_authentication_enabled = each.value.ftp_publish_basic_authentication_enabled
  public_network_access_enabled            = each.value.public_network_access_enabled
  key_vault_reference_identity_id          = each.value.key_vault_reference_identity_id

  virtual_network_subnet_id = each.value.subnet_key != null ? local.subnet_ids[each.value.subnet_key] : each.value.subnet_id

  app_settings = merge(
    each.value.app_settings,
    each.value.application_insights_key != null || each.value.application_insights_id != null ? {
      "APPLICATIONINSIGHTS_CONNECTION_STRING" = (
        each.value.application_insights_key != null
        ? local.application_insights_connection_strings[each.value.application_insights_key]
        : data.azurerm_application_insights.app_service[each.value.application_insights_id].connection_string
      )
    } : {},
    each.value.application_stack.continuous_deployment == true ? {
      "DOCKER_ENABLE_CI" = "true"
    } : {},
    local.app_settings_from_kv_resolved[each.key]
  )

  site_config {
    always_on                               = each.value.site_config.always_on
    worker_count                            = each.value.site_config.worker_count
    ftps_state                              = each.value.site_config.ftps_state
    local_mysql_enabled                     = each.value.site_config.local_mysql_enabled
    http2_enabled                           = each.value.site_config.http2_enabled
    health_check_path                       = each.value.site_config.health_check_path
    health_check_eviction_time_in_min       = each.value.site_config.health_check_eviction_time_in_min
    use_32_bit_worker                       = coalesce(each.value.site_config.use_32_bit_worker, each.value.site_config.use_32_bit_worker_process, false)
    container_registry_use_managed_identity = each.value.site_config.container_registry_use_managed_identity
    app_command_line                        = each.value.site_config.app_command_line
    websockets_enabled                      = each.value.site_config.websockets_enabled
    ip_restriction_default_action           = each.value.site_config.ip_restriction_default_action != null ? each.value.site_config.ip_restriction_default_action : (each.value.allow_front_door_access_restriction_front_door_id != null ? "Deny" : "Allow")
    scm_ip_restriction_default_action       = each.value.site_config.scm_ip_restriction_default_action
    vnet_route_all_enabled                  = each.value.site_config.vnet_route_all_enabled

    application_stack {
      php_version       = each.value.application_stack.php_version
      java_version      = each.value.application_stack.java_version
      node_version      = each.value.application_stack.node_version
      python_version    = each.value.application_stack.python_version
      dotnet_version    = each.value.application_stack.dotnet_version
      docker_image_name = each.value.application_stack.docker_image_name
      docker_registry_url = each.value.application_stack.docker_registry_url != null ? each.value.application_stack.docker_registry_url : (
        each.value.application_stack.container_registry_key != null && each.value.application_stack.docker_image_name != null
        ? "https://${azurerm_container_registry.this[each.value.application_stack.container_registry_key].login_server}"
        : null
      )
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

    dynamic "auto_heal_setting" {
      for_each = each.value.autoheal != null ? [each.value.autoheal] : []

      content {
        action {
          action_type                    = auto_heal_setting.value.action.action_type
          minimum_process_execution_time = auto_heal_setting.value.action.minimum_process_execution_time
        }
        trigger {
          status_code {
            count             = auto_heal_setting.value.trigger.count
            interval          = auto_heal_setting.value.trigger.interval
            status_code_range = auto_heal_setting.value.trigger.status_code_range
            sub_status        = auto_heal_setting.value.trigger.sub_status
            win32_status_code = auto_heal_setting.value.trigger.win32_status_code
          }
        }
      }
    }
  }

  # GitHub source control adds the integration's user-assigned identity next to the caller's identity
  dynamic "identity" {
    for_each = each.value.identity != null || contains(keys(local.linux_web_apps_github), each.key) ? [1] : []

    content {
      type = (
        local.linux_web_app_system_identity[each.key] && (
          contains(keys(local.linux_web_apps_github), each.key) || (each.value.identity != null && can(regex("UserAssigned", try(each.value.identity.type, ""))))
        ) ? "SystemAssigned, UserAssigned" : local.linux_web_app_system_identity[each.key] ? "SystemAssigned" : "UserAssigned"
      )

      identity_ids = concat(
        each.value.identity != null && can(regex("UserAssigned", try(each.value.identity.type, ""))) ? coalesce(each.value.identity.identity_ids, []) : [],
        contains(keys(local.linux_web_apps_github), each.key) ? [azurerm_user_assigned_identity.github_integration[each.key].id] : []
      )
    }
  }

  dynamic "logs" {
    for_each = each.value.logs != null ? [each.value.logs] : []

    content {
      detailed_error_messages = logs.value.detailed_error_messages
      failed_request_tracing  = logs.value.failed_request_tracing

      dynamic "http_logs" {
        for_each = logs.value.http_logs != null ? [logs.value.http_logs] : []

        content {
          dynamic "azure_blob_storage" {
            for_each = http_logs.value.azure_blob_storage != null ? [http_logs.value.azure_blob_storage] : []

            content {
              retention_in_days = azure_blob_storage.value.retention_in_days
              sas_url           = sensitive(azure_blob_storage.value.sas_url)
            }
          }

          dynamic "file_system" {
            for_each = http_logs.value.file_system != null ? [http_logs.value.file_system] : []

            content {
              retention_in_days = file_system.value.retention_in_days
              retention_in_mb   = file_system.value.retention_in_mb
            }
          }
        }
      }

      dynamic "application_logs" {
        for_each = logs.value.application_logs != null ? [logs.value.application_logs] : []

        content {
          dynamic "azure_blob_storage" {
            for_each = application_logs.value.azure_blob_storage != null ? [application_logs.value.azure_blob_storage] : []

            content {
              level             = azure_blob_storage.value.level
              retention_in_days = azure_blob_storage.value.retention_in_days
              sas_url           = sensitive(azure_blob_storage.value.sas_url)
            }
          }

          file_system_level = application_logs.value.file_system_level
        }
      }
    }
  }

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {}),
    each.value.allow_front_door_access_restriction_front_door_id != null ? {
      "frontdoor" = "true",
      "hardened"  = "true"
      } : {
      "frontdoor" = "false",
      "hardened"  = "false"
    },
    # Portal links to the Application Insights resource and the image's registry
    each.value.application_insights_key != null || each.value.application_insights_id != null ? {
      "hidden-link: /app-insights-resource-id" = each.value.application_insights_key != null ? local.application_insights_ids[each.value.application_insights_key] : each.value.application_insights_id
    } : {},
    contains(keys(local.linux_web_apps_with_registry), each.key) ? {
      "hidden-link: acrResourceId" = jsonencode({
        subscriptionId    = split("/", local.linux_web_app_registry_ids[each.key])[2]
        resourceGroupName = split("/", local.linux_web_app_registry_ids[each.key])[4]
        registryName      = split("/", local.linux_web_app_registry_ids[each.key])[8]
      })
    } : {}
  )
}

# ===================== SSL Certificates and Custom Domains =====================
resource "azurerm_app_service_custom_hostname_binding" "linux_webapp" {
  for_each = {
    for item in local.linux_web_apps_with_domains :
    "${item.app_key}-${item.domain}" => item
  }

  hostname            = each.value.domain
  resource_group_name = azurerm_linux_web_app.this[each.value.app_key].resource_group_name
  app_service_name    = azurerm_linux_web_app.this[each.value.app_key].name

  # The binding's SSL state is managed by azurerm_app_service_certificate_binding
  lifecycle {
    ignore_changes = [ssl_state, thumbprint]
  }
}

data "azurerm_key_vault_secret" "linux_web_app_certificate_secret" {
  for_each = { for k, v in local.key_vault_certificates : k => v if v.secret_name != null }

  name         = each.value.secret_name
  key_vault_id = each.value.key_vault_id
}

data "azurerm_key_vault_secret" "linux_web_app_certificate_certificate" {
  for_each = { for k, v in local.key_vault_certificates : k => v if v.certificate_name != null }

  name         = each.value.certificate_name
  key_vault_id = each.value.key_vault_id
}

# Certificate imported by key vault secret reference: App Service follows renewals
resource "azurerm_app_service_certificate" "app_service_certificate_as_secret" {
  for_each = { for k, v in local.key_vault_certificates : k => v if v.secret_name != null }

  name                = each.value.name != null ? each.value.name : "${each.value.key}-${each.value.location}"
  location            = each.value.location
  resource_group_name = azurerm_resource_group.this.name
  key_vault_secret_id = data.azurerm_key_vault_secret.linux_web_app_certificate_secret[each.key].versionless_id

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}

# Certificate imported once as a PFX
resource "azurerm_app_service_certificate" "app_service_certificate_as_certificate" {
  for_each = { for k, v in local.key_vault_certificates : k => v if v.certificate_name != null }

  name                = each.value.name != null ? each.value.name : "${each.value.key}-${each.value.location}"
  location            = each.value.location
  resource_group_name = azurerm_resource_group.this.name
  pfx_blob            = data.azurerm_key_vault_secret.linux_web_app_certificate_certificate[each.key].value

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}

resource "azurerm_app_service_certificate_binding" "linux_key_vault_certificate_as_secret" {
  for_each = {
    for item in local.linux_web_apps_with_key_vault_certificates :
    "${item.app_key}-${item.domain}" => item
    if item.secret_name != null
  }

  hostname_binding_id = azurerm_app_service_custom_hostname_binding.linux_webapp[each.key].id
  certificate_id      = azurerm_app_service_certificate.app_service_certificate_as_secret[each.value.certificate_full_key].id
  ssl_state           = "SniEnabled"
}

resource "azurerm_app_service_certificate_binding" "linux_key_vault_certificate_as_certificate" {
  for_each = {
    for item in local.linux_web_apps_with_key_vault_certificates :
    "${item.app_key}-${item.domain}" => item
    if item.certificate_name != null
  }

  hostname_binding_id = azurerm_app_service_custom_hostname_binding.linux_webapp[each.key].id
  certificate_id      = azurerm_app_service_certificate.app_service_certificate_as_certificate[each.value.certificate_full_key].id
  ssl_state           = "SniEnabled"
}

# Free App Service managed certificate (the domain's DNS must already point at the app)
resource "azurerm_app_service_managed_certificate" "linux_webapp" {
  for_each = {
    for item in local.linux_web_apps_with_domains :
    "${item.app_key}-${item.domain}" => item
    if item.app_service_managed_certificate
  }

  custom_hostname_binding_id = azurerm_app_service_custom_hostname_binding.linux_webapp[each.key].id

  tags = merge(local.common_tags, coalesce(local.linux_web_apps[each.value.app_key].tags, {}))
}

resource "azurerm_app_service_certificate_binding" "linux_managed_certificate" {
  for_each = azurerm_app_service_managed_certificate.linux_webapp

  hostname_binding_id = azurerm_app_service_custom_hostname_binding.linux_webapp[each.key].id
  certificate_id      = each.value.id
  ssl_state           = "SniEnabled"
}

# Key Vault Secrets User for app settings that reference key vault secrets
resource "azurerm_role_assignment" "webapp_kv_app_settings_access" {
  for_each = local.webapp_kv_app_settings_role_assignments

  scope                = each.value.key_vault_key != null ? local.key_vault_ids[each.value.key_vault_key] : each.value.key_vault_id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_linux_web_app.this[each.value.app_name].identity[0].principal_id
  description          = "Key vault references in the app settings of web app ${azurerm_linux_web_app.this[each.value.app_name].name}"
}

# Diagnostic settings for Linux web apps
resource "azurerm_monitor_diagnostic_setting" "linux_webapp_diagnostic" {
  for_each = local.app_service_webapp_diagnostic_settings

  name               = each.value.name != null ? each.value.name : "${var.project_name}-${each.value.web_app}-${var.environment}-${local.location_abbreviation}-${each.value.key}-diagnostic"
  target_resource_id = azurerm_linux_web_app.this[each.value.web_app].id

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

# =================== GitHub Integration ===================
# User-assigned identity that GitHub Actions logs in with (OIDC) to deploy the app
resource "azurerm_user_assigned_identity" "github_integration" {
  for_each = local.linux_web_apps_github

  name                = each.value.name != null ? each.value.name : lower("${local.project_short_name}-${coalesce(each.value.key, each.key)}-${var.environment}-${local.location_abbreviation_app_service_plan[each.value.app_service_plan]}-github-integration")
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location            = azurerm_resource_group.this.location

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}

# Trusts workflow runs of the configured repository branch
resource "azurerm_federated_identity_credential" "github_integration" {
  for_each = local.linux_web_apps_github

  name                      = "${var.project_name}-${each.key}-${var.environment}-oidc-federated-credential"
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = "https://token.actions.githubusercontent.com"
  user_assigned_identity_id = azurerm_user_assigned_identity.github_integration[each.key].id
  subject                   = "repo:${trimsuffix(replace(each.value.source_control.repo_url, "https://github.com/", ""), ".git")}:ref:refs/heads/${coalesce(each.value.source_control.branch, "main")}"
}

resource "azurerm_role_assignment" "github_integration" {
  for_each = local.linux_web_apps_github

  principal_id         = azurerm_user_assigned_identity.github_integration[each.key].principal_id
  role_definition_name = "Website Contributor"
  scope                = azurerm_linux_web_app.this[each.key].id
}

# ================= Source Control Integration =================
# Token read from a key vault secret
data "azurerm_key_vault_secret" "source_control_token" {
  for_each = local.linux_web_apps_with_source_control_token

  name = each.value.source_control.token.secret_name
  key_vault_id = (
    each.value.source_control.token.key_vault_key != null ? local.key_vault_ids[each.value.source_control.token.key_vault_key] :
    each.value.source_control.token.key_vault_id != null ? each.value.source_control.token.key_vault_id :
    "/subscriptions/${data.azurerm_client_config.current.subscription_id}/resourceGroups/${each.value.source_control.token.key_vault_resource_group}/providers/Microsoft.KeyVault/vaults/${each.value.source_control.token.key_vault_name}"
  )
}

# Subscription-wide source control token (one per type)
resource "azurerm_source_control_token" "this" {
  for_each = local.linux_web_apps_with_source_control_token

  type  = each.value.source_control.token.type
  token = data.azurerm_key_vault_secret.source_control_token[each.key].value
}

resource "azurerm_app_service_source_control" "this" {
  for_each = { for k, v in local.linux_web_apps : k => v if v.source_control != null }

  app_id                 = azurerm_linux_web_app.this[each.key].id
  repo_url               = each.value.source_control.repo_url
  branch                 = each.value.source_control.branch
  use_manual_integration = each.value.source_control.use_manual_integration

  dynamic "github_action_configuration" {
    for_each = try(each.value.source_control.type, null) == "GitHub" && try(each.value.source_control.github_action_configuration, null) != null ? [each.value.source_control.github_action_configuration] : []

    content {
      generate_workflow_file = github_action_configuration.value.generate_workflow_file

      dynamic "code_configuration" {
        for_each = local.webapp_github_code_config[each.key] != null && github_action_configuration.value.container_configuration == null ? [local.webapp_github_code_config[each.key]] : []

        content {
          runtime_stack   = code_configuration.value.runtime_stack
          runtime_version = code_configuration.value.runtime_version
        }
      }

      dynamic "container_configuration" {
        for_each = github_action_configuration.value.container_configuration != null ? [github_action_configuration.value.container_configuration] : []

        content {
          image_name   = container_configuration.value.image_name
          registry_url = container_configuration.value.registry_url
        }
      }
    }
  }

  lifecycle {
    ignore_changes = [github_action_configuration]
  }

  depends_on = [azurerm_source_control_token.this]
}

# ===================== Container registry =====================
# Webhook that redeploys the app when its image is pushed (continuous_deployment).
# Not created for registries in another subscription (acr_location set): see output linux_web_app_acr_webhook_uris.
resource "azurerm_container_registry_webhook" "linux_webapp_webhook" {
  for_each = local.linux_web_apps_with_webhook

  name = substr(replace("${local.project_short_name}${each.key}${var.environment}", "/[^a-zA-Z0-9]/", ""), 0, 50)
  location = (
    each.value.application_stack.container_registry_key != null
    ? azurerm_container_registry.this[each.value.application_stack.container_registry_key].location
    : data.azurerm_container_registry.linux_webapp_acr[each.key].location
  )
  resource_group_name = (
    each.value.application_stack.container_registry_key != null
    ? azurerm_container_registry.this[each.value.application_stack.container_registry_key].resource_group_name
    : split("/", each.value.application_stack.acr_id)[4]
  )
  registry_name = (
    each.value.application_stack.container_registry_key != null
    ? azurerm_container_registry.this[each.value.application_stack.container_registry_key].name
    : split("/", each.value.application_stack.acr_id)[8]
  )
  # Kudu registry webhook, authenticated with the app's publishing credentials
  service_uri = "https://${azurerm_linux_web_app.this[each.key].site_credential[0].name}:${azurerm_linux_web_app.this[each.key].site_credential[0].password}@${azurerm_linux_web_app.this[each.key].name}.scm.azurewebsites.net/api/registry/webhook"
  actions     = ["push"]
  scope       = each.value.application_stack.docker_image_name

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}

# AcrPull for the app's SystemAssigned identity when it pulls images with its managed identity
resource "azurerm_role_assignment" "linux_webapp_acr_pull" {
  for_each = {
    for k, v in local.linux_web_apps_with_registry : k => v
    if v.site_config.container_registry_use_managed_identity && local.linux_web_app_system_identity[k]
  }

  scope                            = local.linux_web_app_registry_ids[each.key]
  role_definition_name             = "AcrPull"
  principal_id                     = azurerm_linux_web_app.this[each.key].identity[0].principal_id
  skip_service_principal_aad_check = true
}

# ===================== Alerts =====================
resource "azurerm_monitor_activity_log_alert" "resource_health_alert" {
  for_each = { for k, v in local.linux_web_apps : k => v if try(v.alert_rules.resource_health, null) != null }

  name                = "resource-health-${azurerm_linux_web_app.this[each.key].name}"
  resource_group_name = azurerm_linux_web_app.this[each.key].resource_group_name
  location            = "global"
  scopes              = [azurerm_linux_web_app.this[each.key].id]
  description         = "Resource Health alert for ${azurerm_linux_web_app.this[each.key].name}"
  enabled             = each.value.alert_rules.resource_health.enabled

  criteria {
    category = "ResourceHealth"
  }

  action {
    action_group_id = each.value.alert_rules.resource_health.action_group_key != null ? local.action_group_ids[each.value.alert_rules.resource_health.action_group_key] : each.value.alert_rules.resource_health.action_group_id
  }

  tags = merge(local.common_tags, { "webapp_name" = azurerm_linux_web_app.this[each.key].name })
}

# Container start-up failures, from AppServicePlatformLogs in Log Analytics
resource "azurerm_monitor_scheduled_query_rules_alert" "container_failures" {
  for_each = {
    for k, v in local.linux_web_apps : k => v
    if try(v.alert_rules.container_failures, null) != null && (
      try(v.alert_rules.container_failures.log_analytics_workspace_key, null) != null || try(v.alert_rules.container_failures.log_analytics_workspace_id, null) != null
    )
  }

  name                = "${azurerm_linux_web_app.this[each.key].name}-container-startup-failure"
  resource_group_name = azurerm_linux_web_app.this[each.key].resource_group_name
  location            = azurerm_linux_web_app.this[each.key].location

  action {
    action_group = [
      each.value.alert_rules.container_failures.action_group_key != null ? local.action_group_ids[each.value.alert_rules.container_failures.action_group_key] : each.value.alert_rules.container_failures.action_group_id
    ]
  }

  data_source_id = each.value.alert_rules.container_failures.log_analytics_workspace_key != null ? local.log_analytics_workspace_ids[each.value.alert_rules.container_failures.log_analytics_workspace_key] : each.value.alert_rules.container_failures.log_analytics_workspace_id

  description = "Alert when the ${azurerm_linux_web_app.this[each.key].name} App Service Linux container fails to start."
  enabled     = each.value.alert_rules.container_failures.enabled
  severity    = 0 # Critical
  frequency   = 5
  time_window = 5

  # Managed identity token warnings are noise for start-up failures
  query = <<-KUSTO
    AppServicePlatformLogs
    | where Level in ("Warning", "Error", "Critical")
    | where Message !has "_managedIdentity" and Message !has "ManagedIdentity"
    | extend SiteName = extract(@"([^/]+)$", 1, _ResourceId)
    | where SiteName =~ "${azurerm_linux_web_app.this[each.key].name}"
    | summarize Count = count() by Host, Message, bin(TimeGenerated, 5m)
    | where Count >= 2
  KUSTO

  trigger {
    operator  = "GreaterThan"
    threshold = 0
  }

  tags = merge(local.common_tags, { "webapp_name" = azurerm_linux_web_app.this[each.key].name })
}
