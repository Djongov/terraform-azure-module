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
    # administrator_password_secret_name = "db-admin-password" # defaults to "<server name>-password"

    zone                          = "1"
    public_network_access_enabled = true
    allow_azure_services          = false # true adds the 0.0.0.0 "allow Azure services" rule
    backup_retention_days         = 7
    geo_redundant_backup_enabled  = false
    auto_grow_enabled             = true

    administrator_login           = "pgadmin"
    password_auth_enabled         = true
    active_directory_auth_enabled = true

    identity = { type = "UserAssigned" } # without identity_ids the module creates the identity

    maintenance_window = { day_of_week = 0, start_hour = 2, start_minute = 0 } # Sunday 02:00 UTC

    firewall_rules = {
      office = { start_ip_address = "203.0.113.10", end_ip_address = "203.0.113.10" }
    }

    databases = {
      app = {}
    }

    # High availability needs a General Purpose or Memory Optimized SKU
    # high_availability = { mode = "ZoneRedundant", standby_availability_zone = "2" }

    # Private endpoint into an existing subnet (or subnet_key = "<vnet_key>/<subnet_key>" of var.vnets),
    # registered in a privatelink.postgres.database.azure.com zone (or private_dns_zone_key of var.private_dns_zones)
    # subnet_id           = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/virtualNetworks/<vnet>/subnets/<subnet>"
    # private_dns_zone_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/privateDnsZones/privatelink.postgres.database.azure.com"

    # Or VNet integration: a subnet delegated to Microsoft.DBforPostgreSQL/flexibleServers (public access is then disabled).
    # Cannot be combined with a private endpoint and requires a private DNS zone.
    # delegated_subnet_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/virtualNetworks/<vnet>/subnets/<subnet>"
    # private_dns_zone_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/privateDnsZones/<name>.postgres.database.azure.com"

    # Diagnostic settings, needs an existing Log Analytics workspace (or log_analytics_workspace_key of var.log_analytics_workspaces)
    # diagnostic_settings = {
    #   law = {
    #     log_analytics_workspace_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.OperationalInsights/workspaces/<workspace>"
    #     log_categories = {
    #       PostgreSQLLogs = true
    #       AllMetrics     = true
    #     }
    #   }
    # }

    # Opens the firewall for the possible outbound IPs of a web app from var.web_apps.
    # The web app must already exist: its IPs are unknown while it is being created, and
    # the plan fails with "Invalid for_each argument". Add this after the web app is deployed.
    # allow_firewall_webapp = "api"

    # Only with create_mode "GeoRestore" or "PointInTimeRestore":
    # create_mode                       = "PointInTimeRestore"
    # source_server_id                  = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.DBforPostgreSQL/flexibleServers/<server>"
    # point_in_time_restore_time_in_utc = "2026-01-01T00:00:00Z"

    # Send a separately generated password through the write-only argument instead;
    # bump the version to rotate it.
    # administrator_password_wo         = "generate"
    # administrator_password_wo_version = 1
  }

  # Read replica of the server above (General Purpose or Memory Optimized SKUs only)
  # db-replica = {
  #   version           = "17"
  #   sku_name          = "GP_Standard_D2ds_v5"
  #   storage_mb        = 32768
  #   create_mode       = "Replica"
  #   source_server_key = "db" # or source_server_id = "<existing server id>"
  # }
}
