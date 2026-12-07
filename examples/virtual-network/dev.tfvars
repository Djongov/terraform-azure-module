subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

vnets = {
  hub = {
    address_space = ["10.10.0.0/16"]
    # dns_servers = ["10.10.0.4"]

    subnets = {
      app = {
        address_prefix    = "10.10.1.0/24"
        service_endpoints = ["Microsoft.KeyVault", "Microsoft.Storage"]
        nat_gateway_key   = "egress" # NAT gateway from nat_gateways below
        # Delegation, e.g. for App Service VNet integration
        delegation = {
          name            = "app-service"
          delegation_name = "Microsoft.Web/serverFarms"
        }
        # A network security group with these rules is created and attached
        nsg_rules = {
          allow-https = {
            priority               = 100
            direction              = "Inbound"
            access                 = "Allow"
            protocol               = "Tcp"
            destination_port_range = "443"
            source_address_prefix  = "Internet"
          }
        }
        # A route table with these routes is created and attached
        route_table = {
          bgp_route_propagation_enabled = false
          routes = [
            { name = "internet", address_prefix = "0.0.0.0/0", next_hop_type = "Internet" },
            # { name = "via-firewall", address_prefix = "0.0.0.0/0", next_hop_type = "VirtualAppliance", next_hop_in_ip_address = "10.10.0.4" },
          ]
        }
        # Subnet flow logs; see the network-watcher example
        # flow_logs = {
        #   network_watcher_name        = "NetworkWatcher_westeurope" # or network_watcher_key
        #   storage_account_id          = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Storage/storageAccounts/<account>" # or storage_account_key
        #   log_analytics_workspace_id  = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.OperationalInsights/workspaces/<workspace>" # or log_analytics_workspace_key
        # }
      }
      private-endpoints = {
        address_prefix = "10.10.2.0/24"
      }
    }

    # Link this vnet into private DNS zones from private_dns_zones (the map key names the zone),
    # or into zones managed elsewhere with private_dns_zone_id
    private_dns_zone_links = {
      blob = {}
      # shared-postgres = { private_dns_zone_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/privateDnsZones/privatelink.postgres.database.azure.com" }
    }

    # Peering to a vnet managed elsewhere; bidirectional also creates the remote side (needs permissions there)
    # peering = {
    #   shared = {
    #     remote_virtual_network_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/virtualNetworks/<vnet>"
    #     allow_forwarded_traffic   = true
    #     bidirectional             = true
    #   }
    # }

    # diagnostic_settings = {
    #   law = {
    #     log_analytics_workspace_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.OperationalInsights/workspaces/<workspace>" # or log_analytics_workspace_key
    #     log_categories             = { VMProtectionAlerts = true, AllMetrics = true }
    #   }
    # }
  }
}

# NAT gateway used by the app subnet above (see also the nat-gateway example)
nat_gateways = {
  egress = {}
}

# Private DNS zone linked by the vnet above (see also the private-dns-zone example)
private_dns_zones = {
  blob = { name = "privatelink.blob.core.windows.net" }
}
