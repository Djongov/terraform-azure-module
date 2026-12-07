subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

# Optional: a vnet to connect to the hub
vnets = {
  app = {
    address_space = ["10.0.0.0/16"]
  }
}

aad_point_to_site_vpns = {
  main = {
    virtual_hub_address_prefix = "10.100.0.0/24"   # Outside every connected vnet
    client_address_pool        = ["172.16.0.0/24"] # Addresses handed to VPN clients
    scale_unit                 = 1
    # dns_servers = ["10.0.0.4"] # e.g. a DNS Private Resolver inbound endpoint

    vnet_connections = {
      app = { vnet_key = "app", internet_security_enabled = false }
      # other = { virtual_network_id = "<existing-vnet-id>" }
    }

    # Defaults to the Microsoft-registered Azure VPN Client app ID and the current tenant
    # aad_audience  = "<custom-app-registration-client-id>"
    # aad_tenant_id = "<tenant-id>"
  }
}
