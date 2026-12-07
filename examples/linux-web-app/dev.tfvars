subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

# A web app needs an App Service plan
app_service_plans = {
  linux = {
    sku     = "B1"
    os_type = "Linux"
  }
}

web_apps = {
  api = {
    app_service_plan = "linux"
    app_settings = {
      NODE_ENV = "production"
    }
    identity = { type = "SystemAssigned" }

    site_config = {
      always_on                         = true
      health_check_path                 = "/health"
      health_check_eviction_time_in_min = 5
      cors = {
        allowed_origins     = ["https://www.example.com"]
        support_credentials = true
      }
    }

    # Code: node/python/php/java/dotnet versions. Container: see the commented block below.
    application_stack = {
      node_version = "22-lts"
    }

    autoheal = {
      action = { action_type = "Recycle", minimum_process_execution_time = "00:01:00" }
      trigger = {
        count             = 10
        interval          = "00:05:00"
        status_code_range = "500-599"
      }
    }

    logs = {
      detailed_error_messages = true
      failed_request_tracing  = true
      http_logs = {
        file_system = { retention_in_days = 7, retention_in_mb = 35 }
      }
      application_logs = {
        file_system_level = "Information"
      }
    }

    custom_ip_restrictions = [
      { name = "office", action = "Allow", priority = 200, ip_address = "203.0.113.10/32" },
    ]

    # Creates a user-assigned identity with a GitHub OIDC federated credential,
    # gives it Website Contributor and wires up source control
    source_control = {
      type     = "GitHub"
      repo_url = "https://github.com/example-org/example-api"
      branch   = "main"
      github_action_configuration = {
        generate_workflow_file = false
      }
    }

    # ---- Optional, needs existing resources --------------------------------

    # App settings as key vault references; grants Key Vault Secrets User on the vault
    # app_settings_from_key_vault = {
    #   shared = {
    #     key_vault_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.KeyVault/vaults/<vault>" # or key_vault_key for a vault from var.key_vaults
    #     app_settings = { API_KEY = "api-key" } # env var name => secret name
    #   }
    # }

    # Custom domain with a certificate from webapp_ssl_certificates (below)
    # custom_domains = {
    #   "api.example.com" = { key_vault_certificate = "api-tls" }
    # }

    # diagnostic_settings = {
    #   law = {
    #     log_analytics_workspace_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.OperationalInsights/workspaces/<workspace>"
    #     log_categories = {
    #       AppServiceHTTPLogs     = true
    #       AppServiceConsoleLogs  = true
    #       AppServicePlatformLogs = true
    #       AllMetrics             = true
    #     }
    #   }
    # }

    # alert_rules = {
    #   resource_health = {
    #     enabled         = true
    #     action_group_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Insights/actionGroups/<group>"
    #   }
    # }
  }

  # Container app pulling from an existing ACR with its managed identity (AcrPull),
  # plus an ACR webhook for continuous deployment
  # worker = {
  #   app_service_plan = "linux"
  #   app_settings     = {}
  #   identity         = { type = "SystemAssigned" }
  #   site_config = {
  #     container_registry_use_managed_identity = true
  #   }
  #   application_stack = {
  #     docker_image_name     = "worker:latest"
  #     docker_registry_url   = "https://<registry>.azurecr.io"
  #     acr_id                = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.ContainerRegistry/registries/<registry>"
  #     continuous_deployment = true
  #     # acr_location        = "westeurope" # ACR in another subscription: skips the webhook (see output linux_web_app_acr_webhook_uris)
  #   }
  # }
}

# Certificates imported from an existing key vault, per location, for custom domains
# webapp_ssl_certificates = {
#   locations = {
#     westeurope = {
#       api-tls = {
#         secret_name  = "api-example-com" # recommended, follows renewals; or certificate_name (map key must equal it)
#         key_vault_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.KeyVault/vaults/<vault>"
#       }
#     }
#   }
# }
