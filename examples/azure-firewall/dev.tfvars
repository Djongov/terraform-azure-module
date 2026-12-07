subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

# Hard dependency: the firewall subnet must be named AzureFirewallSubnet (at least /26)
vnets = {
  hub = {
    address_space = ["10.0.0.0/16"]
    subnets = {
      firewall = { address_prefix = "10.0.0.0/26", name = "AzureFirewallSubnet" }
      # Required for the Basic SKU / forced tunnelling (management_ip_configuration)
      # firewall-mgmt = { address_prefix = "10.0.0.64/26", name = "AzureFirewallManagementSubnet" }
    }
  }
}

azure_firewalls = {
  hub = {
    sku_name          = "AZFW_VNet"
    sku_tier          = "Standard" # Basic, Standard or Premium
    threat_intel_mode = "Alert"    # Off, Alert or Deny
    zones             = ["1", "2", "3"]
    subnet_key        = "hub/firewall" # "<vnet_key>/<subnet_key>", or subnet_id for an existing subnet
    # management_ip_configuration = { subnet_key = "hub/firewall-mgmt" }
    # firewall_policy_id = "<existing-firewall-policy-id>" # Attach an existing policy instead of creating one

    dns = { proxy_enabled = true, servers = [] } # Empty servers = Azure-provided DNS

    # IDPS (Premium tier only)
    # intrusion_detection = {
    #   mode = "Alert" # Off, Alert or Deny
    #   signature_overrides = [{ id = "<signature-id>", state = "Off" }]
    #   traffic_bypass = [{ name = "backup", protocol = "TCP", source_addresses = ["10.1.0.0/24"], destination_addresses = ["10.2.0.0/24"], destination_ports = ["443"] }]
    # }

    threat_intelligence_allowlist = {
      fqdns        = ["*.example.com"]
      ip_addresses = ["203.0.113.10"]
    }

    rules = {
      dnat_rule_collections = {
        inbound-dnat = {
          priority = 100
          rules = {
            ssh-jumpbox = {
              protocols         = ["TCP"]
              source_addresses  = ["198.51.100.0/24"]
              destination_ports = ["2222"]
              # destination_address defaults to the firewall public IP
              translated_address = "10.1.0.4"
              translated_port    = 22
            }
          }
        }
      }
      network_rule_collections = {
        allow-network = {
          priority = 200
          action   = "Allow"
          rules = {
            dns = {
              protocols             = ["UDP", "TCP"]
              source_addresses      = ["10.0.0.0/8"]
              destination_addresses = ["168.63.129.16"]
              destination_ports     = ["53"]
            }
            ntp = {
              protocols         = ["UDP"]
              source_addresses  = ["10.0.0.0/8"]
              destination_fqdns = ["time.windows.com"] # FQDNs in network rules need DNS proxy
              destination_ports = ["123"]
            }
          }
        }
      }
      application_rule_collections = {
        allow-web = {
          priority = 300
          action   = "Allow"
          rules = {
            windows-update = {
              source_addresses      = ["10.0.0.0/8"]
              destination_fqdn_tags = ["WindowsUpdate"]
              protocols             = [{ type = "Https", port = 443 }, { type = "Http", port = 80 }]
            }
            example = {
              source_addresses  = ["10.0.0.0/8"]
              destination_fqdns = ["*.example.com"]
              protocols         = [{ type = "Https", port = 443 }]
            }
          }
        }
      }
    }

    # Firewall Policy Analytics
    # insights = { log_analytics_workspace_id = "<log-analytics-workspace-id>", retention_in_days = 30 }

    # diagnostic_settings = {
    #   law = {
    #     log_analytics_workspace_id = "<log-analytics-workspace-id>"
    #     log_categories             = { AZFWApplicationRule = true, AZFWNetworkRule = true, AZFWNatRule = true, AZFWThreatIntel = true, AZFWDnsQuery = true, AllMetrics = true }
    #   }
    # }
    # public_ip_diagnostic_settings = {
    #   law = {
    #     log_analytics_workspace_id = "<log-analytics-workspace-id>"
    #     log_categories             = { DDoSProtectionNotifications = true, AllMetrics = true }
    #   }
    # }
  }
}
