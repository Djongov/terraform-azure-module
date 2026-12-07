subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

# A function app needs an App Service plan ...
app_service_plans = {
  functions = {
    key     = "functions"
    sku     = "B1" # e.g. Y1 (Consumption: leave site_config.always_on unset), EP1, B1, P1v3
    os_type = "Linux"
  }
}

# ... and a storage account for the Functions runtime
storage_accounts = {
  funcstate = {}
}

function_apps = {
  jobs = {
    app_service_plan    = "functions"
    storage_account_key = "funcstate" # or storage_account_id for an existing account
    identity            = { type = "SystemAssigned" }

    functions_extension_version = "~4"
    app_settings = {
      FUNCTIONS_WORKER_RUNTIME = "node"
    }

    site_config = {
      always_on                         = true
      health_check_path                 = "/api/health"
      health_check_eviction_time_in_min = 5
      app_service_logs                  = { disk_quota_mb = 35, retention_period_days = 7 }
      cors = {
        allowed_origins = ["https://portal.azure.com"]
      }
    }

    application_stack = {
      node_version = "22"
      # Container instead of code:
      # docker_image_name   = "jobs:latest"
      # docker_registry_url = "https://<registry>.azurecr.io" # or container_registry_key for a registry from this module
    }

    sticky_settings = {
      app_setting_names = ["FUNCTIONS_WORKER_RUNTIME"]
    }

    custom_ip_restrictions = [
      { name = "office", action = "Allow", priority = 200, ip_address = "203.0.113.10/32" },
    ]

    # ---- Optional, needs existing resources --------------------------------

    # Deploy a package
    # zip_deploy = { file_path = "./function.zip" } # or url = "https://<account>.blob.core.windows.net/<container>/function.zip"

    # Outbound VNet integration (subnet_key = "<vnet_key>/<subnet_key>" for a subnet from var.vnets)
    # subnet_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/virtualNetworks/<vnet>/subnets/<subnet>"

    # application_insights_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Insights/components/<name>" # or application_insights_key

    # app_settings_from_key_vault = {
    #   shared = {
    #     key_vault_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.KeyVault/vaults/<vault>" # or key_vault_key
    #     app_settings = { API_KEY = "api-key" }
    #     secrets      = { DB_PASSWORD = { name = "db-password", version = "<version>" } }
    #   }
    # }

    # source_control = { repo_url = "https://github.com/example-org/example-jobs", branch = "main", use_manual_integration = true }

    # diagnostic_settings = {
    #   law = {
    #     log_analytics_workspace_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.OperationalInsights/workspaces/<workspace>" # or log_analytics_workspace_key
    #     log_categories             = { FunctionAppLogs = true, AllMetrics = true }
    #   }
    # }

    tags = { tier = "jobs" }
  }
}
