subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

# The server's admin password is stored in a key vault: either one created here
# (key_vault_key) or an existing one (key_vault_id).
key_vaults = {
  main = {}
}

postgresql_flexible_servers = {
  db = {
    version       = "17" # 11 - 18
    sku_name      = "B_Standard_B1ms"
    storage_mb    = 32768
    key_vault_key = "main" # or key_vault_id = "<existing key vault id>"

    zone                          = "1"
    public_network_access_enabled = true
    backup_retention_days         = 7
    geo_redundant_backup_enabled  = false
    auto_grow_enabled             = true

    administrator_login           = "pgadmin"
    password_auth_enabled         = true
    active_directory_auth_enabled = true

    identity = { type = "UserAssigned" } # without identity_ids the module creates the identity

    firewall_rules = {
      office = { start_ip_address = "203.0.113.10", end_ip_address = "203.0.113.10" }
    }

    databases = {
      app = {}
    }

    # Diagnostic settings, needs an existing Log Analytics workspace
    # diagnostic_settings = {
    #   law = {
    #     log_analytics_workspace_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.OperationalInsights/workspaces/<workspace>"
    #     log_categories = {
    #       PostgreSQLLogs = true
    #       AllMetrics     = true
    #     }
    #   }
    # }

    # Opens the firewall for the outbound IPs of a web app from var.web_apps.
    # The web app must already exist (its IPs are unknown on the first plan).
    # allow_firewall_webapp = "api"

    # Only with create_mode "Replica", "GeoRestore" or "PointInTimeRestore":
    # create_mode                       = "PointInTimeRestore"
    # administrator_password_wo         = "generate"
    # administrator_password_wo_version = 1
  }
}
