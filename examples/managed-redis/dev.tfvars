subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

managed_redis_clusters = {
  cache = {
    sku_name              = "Balanced_B0"
    public_network_access = "Disabled" # reach it through a private endpoint, or set "Enabled"

    default_database = {
      access_keys_authentication_enabled          = false # Entra ID only
      client_protocol                             = "Encrypted"
      clustering_policy                           = "EnterpriseCluster"
      eviction_policy                             = "NoEviction"
      persistence_redis_database_backup_frequency = "1h"
    }

    # With access keys enabled, the keys are stored in a key vault (key_vault_key of var.key_vaults, or an existing vault)
    # key_vault_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.KeyVault/vaults/<vault>"

    # Private endpoint into an existing subnet (or subnet_key = "<vnet_key>/<subnet_key>" of var.vnets),
    # registered in a privatelink.redis.azure.net zone (or private_dns_zone_key of var.private_dns_zones)
    # subnet_id           = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/virtualNetworks/<vnet>/subnets/<subnet>"
    # private_dns_zone_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/privateDnsZones/privatelink.redis.azure.net"

    # Diagnostic settings, needs an existing Log Analytics workspace (or log_analytics_workspace_key of var.log_analytics_workspaces).
    # ConnectionEvents adds a second setting on the default database.
    # diagnostic_settings = {
    #   law = {
    #     log_analytics_workspace_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.OperationalInsights/workspaces/<workspace>"
    #     log_categories = {
    #       ConnectionEvents = true
    #       AllMetrics       = true
    #     }
    #   }
    # }
  }
}
