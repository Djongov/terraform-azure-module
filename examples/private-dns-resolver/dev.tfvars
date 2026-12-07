subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

# Hard dependency: endpoint subnets (at least /28) delegated to Microsoft.Network/dnsResolvers
vnets = {
  hub = {
    address_space = ["10.0.0.0/16"]
    subnets = {
      dns-inbound  = { address_prefix = "10.0.0.0/28", delegation = { name = "dns", delegation_name = "Microsoft.Network/dnsResolvers", actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"] } }
      dns-outbound = { address_prefix = "10.0.0.16/28", delegation = { name = "dns", delegation_name = "Microsoft.Network/dnsResolvers", actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"] } }
    }
  }
}

private_dns_resolvers = {
  hub = {
    vnet_key = "hub" # Or virtual_network_id for an existing vnet

    inbound_endpoints = {
      main = {
        subnet_key         = "hub/dns-inbound" # "<vnet_key>/<subnet_key>", or subnet_id
        private_ip_address = "10.0.0.4"        # Omit for dynamic allocation
      }
    }

    outbound_endpoints = {
      main = { subnet_key = "hub/dns-outbound" }
    }

    # The forwarding ruleset is created because an outbound endpoint exists
    forwarding_rules = {
      corp = {
        domain_name = "corp.example.com." # Must end with a dot
        target_dns_servers = [
          { ip_address = "192.168.0.10" }, # port defaults to 53
          { ip_address = "192.168.0.11", port = 53 },
        ]
      }
    }

    forwarding_vnet_links = {
      hub = { vnet_key = "hub" }
      # spoke = { virtual_network_id = "<existing-vnet-id>" }
    }
  }
}
