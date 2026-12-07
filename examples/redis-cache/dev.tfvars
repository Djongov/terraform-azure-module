subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

redis_cache_servers = {
  cache = {
    sku_name = "Basic" # Basic, Standard or Premium
    family   = "C"     # C for Basic/Standard, P for Premium
    capacity = 0       # 0-6 for C, 1-5 for P

    minimum_tls_version                     = "1.2"
    public_network_access_enabled           = true
    access_keys_authentication_enabled      = false # Entra ID only
    active_directory_authentication_enabled = true

    patch_schedule = { day_of_week = "Sunday", start_hour_utc = 2 }

    firewall_rules = {
      office = { start_ip_address = "203.0.113.10", end_ip_address = "203.0.113.10" }
    }

    # Entra principals with a data access policy (Data Owner, Data Contributor or Data Reader)
    # data_access_policy_assignments = {
    #   my-app = { object_id = "<object id>", access_policy_name = "Data Contributor" }
    # }

    # Keys of var.web_apps whose system-assigned identity gets "Data Owner" (deploy them in the same module call)
    # web_app_identity_integrations = ["api"]

    # Opens the firewall for the possible outbound IPs of a web app from var.web_apps.
    # The web app must already exist: its IPs are unknown while it is being created, and
    # the plan fails with "Invalid for_each argument". Add this after the web app is deployed.
    # allow_firewall_webapp = "api"

    # Private endpoint into an existing subnet (or subnet_key = "<vnet_key>/<subnet_key>" of var.vnets),
    # registered in a privatelink.redis.cache.windows.net zone (or private_dns_zone_key of var.private_dns_zones)
    # subnet_id           = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/virtualNetworks/<vnet>/subnets/<subnet>"
    # private_dns_zone_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/privateDnsZones/privatelink.redis.cache.windows.net"

    # Diagnostic settings, needs an existing Log Analytics workspace (or log_analytics_workspace_key of var.log_analytics_workspaces)
    # diagnostic_settings = {
    #   law = {
    #     log_analytics_workspace_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.OperationalInsights/workspaces/<workspace>"
    #     log_categories = {
    #       ConnectedClientList           = true
    #       MSEntraAuthenticationAuditLog = true
    #       AllMetrics                    = true
    #     }
    #   }
    # }
  }
}
