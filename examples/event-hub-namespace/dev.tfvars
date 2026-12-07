subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

event_hub_namespaces = {
  events = {
    sku                           = "Standard" # Basic, Standard or Premium
    capacity                      = 1
    auto_inflate_enabled          = true
    maximum_throughput_units      = 4
    local_authentication_enabled  = true
    public_network_access_enabled = true
    minimum_tls_version           = "1.2"

    event_hubs = {
      orders = {
        partition_count   = 2
        cleanup_policy    = "Delete"
        message_retention = 1 # days
      }
      customers = {
        partition_count   = 2
        cleanup_policy    = "Compact"
        message_retention = 1 # days, tombstone retention
      }
    }

    # Private endpoint into an existing subnet (or subnet_key = "<vnet_key>/<subnet_key>" of var.vnets),
    # registered in a privatelink.servicebus.windows.net zone (or private_dns_zone_key of var.private_dns_zones)
    # subnet_id           = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/virtualNetworks/<vnet>/subnets/<subnet>"
    # private_dns_zone_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/privateDnsZones/privatelink.servicebus.windows.net"
  }
}
