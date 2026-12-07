subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

# Used for Grafana diagnostic settings
log_analytics_workspaces = {
  main = {
    retention_in_days = 30
  }
}

# Managed Prometheus workspace that Grafana queries
azure_monitor_workspaces = {
  prometheus = {}
}

managed_grafana = {
  main = {
    grafana_major_version         = "12" # "12" or "13"
    public_network_access_enabled = true
    azure_monitor_workspace_keys  = ["prometheus"] # Keys of azure_monitor_workspaces
    # azure_monitor_workspace_ids = ["<existing-azure-monitor-workspace-id>"]

    # Grants the Grafana identity Monitoring Reader and Monitoring Data Reader on the subscription
    # (requires permission to assign roles at subscription scope)
    subscription_monitoring_reader_enabled = true

    # Grafana roles for Entra principals (object IDs, UPNs or display names)
    # iam = {
    #   users  = { "<user-object-id-or-upn>" = ["Grafana Admin"] }
    #   groups = { "<group-object-id-or-name>" = ["Grafana Viewer"] }
    # }

    # SMTP for alert notifications; the password is read from an existing key vault secret
    # smtp = {
    #   from_address = "grafana@example.com"
    #   from_name    = "Grafana"
    #   host         = "smtp.example.com:587"
    #   user         = "<smtp-user>"
    #   password = {
    #     key_vault_id = "<existing-key-vault-id>"
    #     secret_name  = "<smtp-password-secret-name>"
    #   }
    # }

    diagnostic_settings = {
      logs = {
        log_analytics_workspace_key = "main"
        log_categories = {
          Audit      = true # Grafana login events (separate diagnostic setting)
          AllMetrics = true
        }
      }
    }
  }
}
