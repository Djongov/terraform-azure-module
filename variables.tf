variable "project_name" {
  description = "Important for naming resources. It is used in the naming convention for all resources. It should be short and descriptive."
  type        = string
}

variable "project_short_name" {
  description = "Shorter project name, used where Azure limits name length (key vaults, storage accounts, Log Analytics, ...). Defaults to project_name."
  type        = string
  default     = null
}

variable "repository_name" {
  description = "Optional name of the source repository managing this deployment. When set, it is added to every resource as the \"repository\" tag."
  type        = string
  default     = null
}

variable "location" {
  description = "General resource location"
  type        = string

  validation {
    condition     = contains(keys(local.location_abbreviations), var.location)
    error_message = "location '${var.location}' has no abbreviation. Add it via var.location_abbreviations."
  }
}

variable "location_abbreviations" {
  description = "Additional or overriding location abbreviations used in resource names, merged over the module's built-in map. Add an entry when deploying into a region the built-in map does not cover."
  type        = map(string)
  default     = {}
}

variable "environment" {
  description = "Environment for the application. I.e. dev, staging, prod"
  type        = string
}

variable "subscription_ids" {
  description = "Optional allowlist of subscription ids this deployment may target. Empty means unrestricted."
  type        = list(string)
  default     = []
}

variable "subscription_id" {
  description = "Subscription id where the resources will be deployed"
  type        = string

  validation {
    condition     = length(var.subscription_ids) == 0 || contains(var.subscription_ids, var.subscription_id)
    error_message = "subscription_id must be one of the following subscriptions: ${join(", ", var.subscription_ids)}."
  }
}

variable "common_tags" {
  description = "Common tags to be applied to all resources. It is a map of key-value pairs."
  type        = map(string)
  default     = {}
}

variable "key_vaults" {
  description = "Create RBAC-authorized key vaults"
  type = map(
    object(
      {
        name                = optional(string)             # Overrides default naming
        resource_group_name = optional(string)             # Deploys in different than the module's resource group
        location            = optional(string)             # Overrides default location from var.location
        sku_name            = optional(string, "standard") # "standard" or "premium"

        public_network_access_enabled = optional(bool, true)
        network_bypass                = optional(string, "None") # "AzureServices" or "None"
        network_default_action        = optional(string, "Deny") # "Allow" or "Deny"
        ip_rules                      = optional(list(string))
        subnet_keys                   = optional(list(string)) # "<vnet_key>/<subnet_key>" from var.vnets allowed through the firewall. Subnets need the Microsoft.KeyVault service endpoint
        subnet_ids                    = optional(list(string)) # Existing subnet IDs allowed through the firewall. Subnets need the Microsoft.KeyVault service endpoint

        soft_delete_retention_days = optional(number, 7)
        purge_protection_enabled   = optional(bool, false)
        # Grants Key Vault Secrets Officer to Microsoft first-party services. Each entry is a
        # service principal client ID or display name, or one of the aliases
        # "Microsoft Azure App Service", "Microsoft.Azure.CertificateRegistration", "Microsoft.AzureFrontDoor-Cdn"
        provider_access = optional(list(string), [])
        # Random secrets created in the key vault
        random_secrets = optional(map(object({
          length           = number
          lower            = optional(bool, true)
          upper            = optional(bool, true)
          numeric          = optional(bool, true)
          special          = optional(bool, true)
          min_lower        = optional(number, null)
          min_upper        = optional(number, null)
          min_numeric      = optional(number, null)
          min_special      = optional(number, null)
          override_special = optional(string)
        })))
        # Role assignments. Keys are object IDs, or names: UPN for users, display name for groups and service principals
        iam = optional(object({
          users              = optional(map(list(string)))
          groups             = optional(map(list(string)))
          service_principals = optional(map(list(string)))
        }))
        tags = optional(map(string))
      }
  ))
  default = {}
}

# ======================================================================
# Networking
# ======================================================================

variable "vnets" {
  description = "Virtual networks. Subnets are referenced elsewhere in the module as \"<vnet_key>/<subnet_key>\"."
  type = map(object({
    name                = optional(string) # Overrides default naming
    resource_group_name = optional(string)
    location            = optional(string)
    address_space       = list(string)
    dns_servers         = optional(list(string))

    # Link this vnet into private DNS zones: either a key of var.private_dns_zones
    # (defaults to the entry's own map key) or the ID of a zone managed elsewhere
    private_dns_zone_links = optional(map(object({
      private_dns_zone_key = optional(string)
      private_dns_zone_id  = optional(string)
      name                 = optional(string)
      registration_enabled = optional(bool, false)
      tags                 = optional(map(string))
    })), {})

    peering = optional(map(object({
      name                      = optional(string)
      remote_virtual_network_id = string
      allow_forwarded_traffic   = optional(bool, false)
      allow_gateway_transit     = optional(bool, false)
      use_remote_gateways       = optional(bool, false)
      bidirectional             = optional(bool, false) # Also creates the peering on the remote vnet (needs permissions there)
    })), {})

    subnets = optional(map(object({
      address_prefix                  = string
      name                            = optional(string) # Overrides default naming
      default_outbound_access_enabled = optional(bool, false)
      nat_gateway_key                 = optional(string) # Key of var.nat_gateways
      service_endpoints               = optional(list(string))
      delegation = optional(object({
        name            = string
        delegation_name = string                 # e.g. Microsoft.Web/serverFarms
        actions         = optional(list(string)) # Defaults to join + prepareNetworkPolicies
      }))
      route_table = optional(object({
        bgp_route_propagation_enabled = optional(bool, false)
        routes = optional(list(object({
          name                   = string
          address_prefix         = string
          next_hop_type          = string           # VirtualNetworkGateway, VnetLocal, Internet, VirtualAppliance, None
          next_hop_in_ip_address = optional(string) # Required for VirtualAppliance
        })))
        tags = optional(map(string))
      }))
      nsg_rules = optional(map(object({
        priority                     = number
        direction                    = string # Inbound or Outbound
        access                       = string # Allow or Deny
        protocol                     = string # Tcp, Udp, Icmp or *
        source_port_range            = optional(string, "*")
        destination_port_range       = optional(string, "*")
        source_address_prefix        = optional(string)
        source_address_prefixes      = optional(list(string))
        destination_address_prefix   = optional(string)
        destination_address_prefixes = optional(list(string))
        description                  = optional(string)
      })))
      flow_logs = optional(object({
        enabled = optional(bool, true)
        # Network watcher: a key of var.network_watchers, or an existing watcher by name
        network_watcher_key                 = optional(string)
        network_watcher_name                = optional(string)
        network_watcher_resource_group_name = optional(string, "NetworkWatcherRG")
        # Storage account for the logs: a key of var.storage_accounts or an existing account ID
        storage_account_key      = optional(string)
        storage_account_id       = optional(string)
        retention_policy_in_days = optional(number, 7)
        # Traffic analytics: a key of var.log_analytics_workspaces or an existing workspace ID
        log_analytics_workspace_key           = optional(string)
        log_analytics_workspace_id            = optional(string)
        traffic_analytics_enabled             = optional(bool, true)
        traffic_analytics_interval_in_minutes = optional(number, 10)
      }))
    })), {})

    diagnostic_settings = optional(map(object({
      name                           = optional(string)
      log_analytics_workspace_key    = optional(string) # Key of var.log_analytics_workspaces
      log_analytics_workspace_id     = optional(string)
      storage_account_id             = optional(string)
      eventhub_namespace             = optional(string)
      eventhub_authorization_rule_id = optional(string)
      log_categories = object({
        VMProtectionAlerts = optional(bool)
        AllMetrics         = optional(bool)
      })
    })))

    tags = optional(map(string))
  }))
  default = {}
}

variable "nat_gateways" {
  description = "NAT gateways, each with a static public IP. Attach subnets from var.vnets with their nat_gateway_key, or existing subnets with subnet_ids."
  type = map(object({
    name                    = optional(string) # Overrides default naming
    resource_group_name     = optional(string)
    location                = optional(string)
    sku_name                = optional(string)       # Defaults to Standard
    idle_timeout_in_minutes = optional(number)       # Defaults to 4
    zones                   = optional(list(string)) # At most one zone
    subnet_ids              = optional(list(string)) # Existing subnets to attach
    tags                    = optional(map(string))
  }))
  default = {}
}

variable "network_watchers" {
  description = "Network watchers. Azure creates one per region automatically (NetworkWatcher_<region> in NetworkWatcherRG); declare one here only if you manage them yourself."
  type = map(object({
    name                = optional(string) # Overrides default naming
    resource_group_name = optional(string)
    location            = optional(string)
    tags                = optional(map(string))
  }))
  default = {}
}

variable "private_dns_zones" {
  description = <<-EOT
    Private DNS zones this module creates (set `name`) or references (set `id`, a zone managed elsewhere).
    Exactly one of the two per entry. Other resources select a zone with `private_dns_zone_key`,
    or pass `private_dns_zone_id` directly without an entry here.
  EOT
  type = map(object({
    name                = optional(string) # Zone FQDN, e.g. privatelink.postgres.database.azure.com
    resource_group_name = optional(string)
    id                  = optional(string) # Full ID of an existing zone
    # Links to vnets: a key of var.vnets, or the ID of a vnet managed elsewhere.
    # Vnets of this module can also link themselves through var.vnets[*].private_dns_zone_links.
    vnet_links = optional(map(object({
      vnet_key             = optional(string)
      virtual_network_id   = optional(string)
      name                 = optional(string)
      registration_enabled = optional(bool, false)
      tags                 = optional(map(string))
    })), {})
    tags = optional(map(string))
  }))
  default = {}

  validation {
    condition     = alltrue([for k, v in coalesce(var.private_dns_zones, {}) : (v.id == null) != (v.name == null)])
    error_message = "Each private_dns_zones entry must set exactly one of `name` (create the zone) or `id` (reference an existing zone)."
  }

  validation {
    condition = alltrue(flatten([
      for k, v in coalesce(var.private_dns_zones, {}) : [
        for lk, l in coalesce(v.vnet_links, {}) : (l.vnet_key == null) != (l.virtual_network_id == null)
      ]
    ]))
    error_message = "Each private_dns_zones[*].vnet_links entry must set exactly one of `vnet_key` or `virtual_network_id`."
  }
}

# ======================================================================
# Monitoring
# ======================================================================

variable "log_analytics_workspaces" {
  description = "Log Analytics workspaces. Other resources reference one with `log_analytics_workspace_key`."
  type = map(object({
    name                                    = optional(string) # Overrides default naming
    resource_group_name                     = optional(string)
    location                                = optional(string)
    sku                                     = optional(string, "PerGB2018")
    retention_in_days                       = optional(number) # Defaults to 30
    daily_quota_gb                          = optional(number) # Defaults to -1 (unlimited)
    allow_resource_only_permissions         = optional(bool)
    local_authentication_enabled            = optional(bool, false)
    internet_ingestion_access_type          = optional(string) # Enabled or Disabled
    internet_query_access_type              = optional(string) # Enabled or Disabled
    reservation_capacity_in_gb_per_day      = optional(number) # 100, 200, 300, 400, 500, 1000, 2000 or 5000
    data_collection_rule_id                 = optional(string)
    immediate_data_purge_on_30_days_enabled = optional(bool)
    sentinel_enabled                        = optional(bool, false) # Onboards the workspace to Microsoft Sentinel
    # Role assignments. Keys are object IDs, or names: UPN for users, display name for groups and service principals
    iam = optional(object({
      users              = optional(map(list(string)))
      groups             = optional(map(list(string)))
      service_principals = optional(map(list(string)))
    }))
    tags = optional(map(string))
  }))
  default = {}
}

# ======================================================================
# Networking (firewall, DNS resolver, point-to-site VPN)
# ======================================================================

variable "azure_firewalls" {
  description = "Azure Firewalls, each with a static public IP and (unless firewall_policy_id is set) its own firewall policy and rule collection groups. The firewall subnet must be named AzureFirewallSubnet (set `name = \"AzureFirewallSubnet\"` on the subnet in var.vnets)."
  type = map(object({
    name                = optional(string) # Overrides default naming
    resource_group_name = optional(string)
    location            = optional(string)
    sku_name            = optional(string, "AZFW_VNet") # AZFW_VNet
    sku_tier            = optional(string, "Standard")  # Basic, Standard or Premium
    threat_intel_mode   = optional(string, "Alert")     # Off, Alert or Deny
    zones               = optional(list(string))        # Also applied to the public IP(s)
    public_ip_name      = optional(string)              # Overrides default naming of the public IP
    tags                = optional(map(string))

    # AzureFirewallSubnet: "<vnet_key>/<subnet_key>" of var.vnets, or an existing subnet ID
    subnet_key = optional(string)
    subnet_id  = optional(string)

    # Management IP configuration (forced tunnelling; required by the Basic SKU).
    # The subnet must be named AzureFirewallManagementSubnet. A second public IP is created for it.
    management_ip_configuration = optional(object({
      subnet_key     = optional(string)
      subnet_id      = optional(string)
      public_ip_name = optional(string) # Overrides default naming
    }))

    # Attach an existing firewall policy instead of creating one. When set, every
    # policy setting below (policy_*, dns, intrusion_detection, ..., rule collections) is ignored.
    firewall_policy_id = optional(string)

    # Settings of the policy created by the module
    policy_name              = optional(string) # Overrides default naming
    policy_sku               = optional(string) # Basic, Standard or Premium. Defaults to sku_tier (Azure requires them to match)
    policy_private_ip_ranges = optional(list(string))

    dns = optional(object({
      proxy_enabled = optional(bool, true)
      servers       = optional(list(string), []) # Empty = Azure-provided DNS
    }), {})

    # IDPS, Premium policies only. Omit to keep mode "Alert" with Azure's default
    # private ranges, no overrides and no bypasses.
    #
    # A signature only drops in "Deny" mode if its ruleset default is not alert-only:
    # Azure pins whole categories to alert-only, but the signatures that do drop start
    # dropping immediately. Baseline the AZFWIdpsSignature logs and pin false positives
    # with signature_overrides before switching to Deny.
    intrusion_detection = optional(object({
      mode           = optional(string, "Alert") # Off, Alert or Deny
      private_ranges = optional(list(string), [])

      # Pins one signature to Off/Alert/Deny regardless of mode. id is the
      # 12-digit signature ID from the AZFWIdpsSignature logs.
      signature_overrides = optional(list(object({
        id    = string
        state = string # Off, Alert or Deny
      })), [])

      # Exempts matching traffic from every signature, not just one.
      # Prefer signature_overrides unless the whole flow must not be inspected.
      traffic_bypass = optional(list(object({
        name                  = string
        protocol              = string # ANY, TCP, UDP or ICMP
        description           = optional(string)
        source_addresses      = optional(list(string))
        source_ip_groups      = optional(list(string))
        destination_addresses = optional(list(string))
        destination_ip_groups = optional(list(string))
        destination_ports     = optional(list(string))
      })), [])
    }), {})

    # Threat intelligence allowlist. Omit (or leave both lists empty) for none.
    threat_intelligence_allowlist = optional(object({
      fqdns        = optional(list(string), [])
      ip_addresses = optional(list(string), [])
    }))

    # Firewall Policy Analytics (insights). Omit to disable.
    insights = optional(object({
      log_analytics_workspace_key = optional(string) # Key of var.log_analytics_workspaces
      log_analytics_workspace_id  = optional(string)
      enabled                     = optional(bool, true)
      retention_in_days           = optional(number, 30)
    }))

    # Rule collection groups, one per rule type, created only when non-empty.
    # Group priorities are fixed and follow Azure's processing order:
    # DNAT (100) -> network (200) -> application (300).
    # Collections and rules are keyed by name (name overrides the key).
    rules = optional(object({
      dnat_rule_collections = optional(map(object({
        name     = optional(string)
        priority = number
        action   = optional(string, "Dnat") # Must be Dnat
        rules = map(object({
          name                = optional(string)
          description         = optional(string)
          protocols           = list(string) # TCP and/or UDP
          source_addresses    = optional(list(string))
          source_ip_groups    = optional(list(string))
          destination_address = optional(string) # Defaults to the firewall's public IP
          destination_ports   = list(string)     # Incoming port(s)
          translated_address  = optional(string)
          translated_fqdn     = optional(string)
          translated_port     = number
        }))
      })), {})

      network_rule_collections = optional(map(object({
        name     = optional(string)
        priority = number
        action   = string # Allow or Deny
        rules = map(object({
          name                  = optional(string)
          description           = optional(string)
          protocols             = list(string) # TCP, UDP, ICMP or Any
          source_addresses      = optional(list(string))
          source_ip_groups      = optional(list(string))
          destination_addresses = optional(list(string)) # IPs, CIDRs or service tags
          destination_ip_groups = optional(list(string))
          destination_fqdns     = optional(list(string)) # Requires DNS proxy
          destination_ports     = list(string)
        }))
      })), {})

      application_rule_collections = optional(map(object({
        name     = optional(string)
        priority = number
        action   = string # Allow or Deny
        rules = map(object({
          name                  = optional(string)
          description           = optional(string)
          source_addresses      = optional(list(string))
          source_ip_groups      = optional(list(string))
          destination_fqdns     = optional(list(string))
          destination_fqdn_tags = optional(list(string)) # https://learn.microsoft.com/azure/firewall/fqdn-tags
          destination_addresses = optional(list(string))
          destination_urls      = optional(list(string)) # Premium only; conflicts with destination_fqdns
          web_categories        = optional(list(string))
          terminate_tls         = optional(bool)
          protocols = optional(list(object({
            type = string # Http or Https
            port = number
          })), [])
        }))
      })), {})
    }), {})

    diagnostic_settings = optional(map(object({
      name                           = optional(string)
      log_analytics_workspace_key    = optional(string) # Key of var.log_analytics_workspaces
      log_analytics_workspace_id     = optional(string)
      storage_account_id             = optional(string)
      eventhub_namespace             = optional(string)
      eventhub_authorization_rule_id = optional(string)
      log_categories = object({
        AZFWApplicationRule    = optional(bool)
        AZFWNetworkRule        = optional(bool)
        AZFWNatRule            = optional(bool)
        AZFWThreatIntel        = optional(bool)
        AZFWIdpsSignature      = optional(bool)
        AZFWDnsQuery           = optional(bool)
        AZFWDnsAdditional      = optional(bool)
        AZFWFqdnResolveFailure = optional(bool)
        AZFWFatFlow            = optional(bool)
        AZFWFlowTrace          = optional(bool)
        AllMetrics             = optional(bool)
      })
    })), {})

    public_ip_diagnostic_settings = optional(map(object({
      name                           = optional(string)
      log_analytics_workspace_key    = optional(string) # Key of var.log_analytics_workspaces
      log_analytics_workspace_id     = optional(string)
      storage_account_id             = optional(string)
      eventhub_namespace             = optional(string)
      eventhub_authorization_rule_id = optional(string)
      log_categories = object({
        DDoSProtectionNotifications = optional(bool)
        DDoSMitigationFlowLogs      = optional(bool)
        DDoSMitigationReports       = optional(bool)
        AllMetrics                  = optional(bool)
      })
    })), {})
  }))
  default = {}

  validation {
    condition     = alltrue([for k, v in coalesce(var.azure_firewalls, {}) : (v.subnet_key != null) != (v.subnet_id != null)])
    error_message = "Each azure_firewalls entry needs exactly one of subnet_key or subnet_id."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.azure_firewalls, {}) :
      v.management_ip_configuration == null || try((v.management_ip_configuration.subnet_key != null) != (v.management_ip_configuration.subnet_id != null), false)
    ])
    error_message = "azure_firewalls[*].management_ip_configuration needs exactly one of subnet_key or subnet_id."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.azure_firewalls, {}) :
      v.insights == null || try((v.insights.log_analytics_workspace_key != null) != (v.insights.log_analytics_workspace_id != null), false)
    ])
    error_message = "azure_firewalls[*].insights needs exactly one of log_analytics_workspace_key or log_analytics_workspace_id."
  }
}

variable "private_dns_resolvers" {
  description = "Azure DNS Private Resolvers with inbound/outbound endpoints and, when an outbound endpoint exists, a DNS forwarding ruleset. Endpoint subnets must be in the resolver's vnet and delegated to Microsoft.Network/dnsResolvers. See https://learn.microsoft.com/azure/dns/private-resolver-architecture"
  type = map(object({
    name                = optional(string) # Overrides default naming
    resource_group_name = optional(string)
    location            = optional(string)
    tags                = optional(map(string))

    # Vnet the resolver lives in: a key of var.vnets, or an existing vnet ID
    vnet_key           = optional(string)
    virtual_network_id = optional(string)

    inbound_endpoints = optional(map(object({
      name               = optional(string) # Overrides default naming
      subnet_key         = optional(string) # "<vnet_key>/<subnet_key>" of var.vnets
      subnet_id          = optional(string)
      private_ip_address = optional(string) # Static IP; Dynamic allocation when null
      tags               = optional(map(string))
    })), {})

    outbound_endpoints = optional(map(object({
      name       = optional(string) # Overrides default naming
      subnet_key = optional(string) # "<vnet_key>/<subnet_key>" of var.vnets
      subnet_id  = optional(string)
      tags       = optional(map(string))
    })), {})

    # Forwarding ruleset, created when the resolver has at least one outbound endpoint.
    # It uses every outbound endpoint of the resolver.
    forwarding_ruleset_name = optional(string) # Overrides default naming

    # Keyed by rule name (name overrides the key)
    forwarding_rules = optional(map(object({
      name        = optional(string)
      domain_name = string # Fully qualified, ending with a dot, e.g. "corp.example.com."
      enabled     = optional(bool, true)
      target_dns_servers = list(object({
        ip_address = string
        port       = optional(number, 53)
      }))
    })), {})

    # Vnets that use the forwarding ruleset: a key of var.vnets or an existing vnet ID
    forwarding_vnet_links = optional(map(object({
      name               = optional(string) # Defaults to the map key
      vnet_key           = optional(string)
      virtual_network_id = optional(string)
    })), {})
  }))
  default = {}

  validation {
    condition     = alltrue([for k, v in coalesce(var.private_dns_resolvers, {}) : (v.vnet_key != null) != (v.virtual_network_id != null)])
    error_message = "Each private_dns_resolvers entry needs exactly one of vnet_key or virtual_network_id."
  }

  validation {
    condition = alltrue(flatten([
      for k, v in coalesce(var.private_dns_resolvers, {}) : [
        for ek, ep in merge(coalesce(v.inbound_endpoints, {}), coalesce(v.outbound_endpoints, {})) : (ep.subnet_key != null) != (ep.subnet_id != null)
      ]
    ]))
    error_message = "Each private_dns_resolvers endpoint needs exactly one of subnet_key or subnet_id."
  }

  validation {
    condition = alltrue(flatten([
      for k, v in coalesce(var.private_dns_resolvers, {}) : [
        for lk, l in coalesce(v.forwarding_vnet_links, {}) : (l.vnet_key != null) != (l.virtual_network_id != null)
      ]
    ]))
    error_message = "Each private_dns_resolvers forwarding_vnet_links entry needs exactly one of vnet_key or virtual_network_id."
  }
}

variable "aad_point_to_site_vpns" {
  description = "Point-to-site VPNs with Microsoft Entra ID (Azure AD) authentication over OpenVPN, each built on its own Virtual WAN and virtual hub."
  type = map(object({
    name                = optional(string) # Overrides default naming of the P2S VPN gateway
    resource_group_name = optional(string)
    location            = optional(string)
    tags                = optional(map(string))

    # Name overrides of the supporting resources
    virtual_wan_name              = optional(string)
    virtual_hub_name              = optional(string)
    vpn_server_configuration_name = optional(string)

    # Virtual hub
    virtual_hub_address_prefix = string # At least /24, outside every connected vnet's address space
    virtual_hub_sku            = optional(string, "Standard")

    # Vnets connected to the hub: a key of var.vnets or an existing vnet ID
    vnet_connections = optional(map(object({
      name                      = optional(string) # Overrides default naming
      vnet_key                  = optional(string)
      virtual_network_id        = optional(string)
      internet_security_enabled = optional(bool, false)
    })), {})

    # Gateway
    scale_unit                = optional(number, 1)
    client_address_pool       = list(string) # VPN client address prefixes
    dns_servers               = optional(list(string))
    internet_security_enabled = optional(bool, false) # Routes client internet traffic through the hub

    # Entra ID authentication. audience defaults to the Microsoft-registered
    # Azure VPN Client app ID; set it to your own app registration's client ID
    # when using a custom audience. tenant_id defaults to the current tenant.
    aad_audience  = optional(string, "c632b3df-fb67-4d84-bdcf-b95ad541b5c8")
    aad_tenant_id = optional(string)
  }))
  default = {}

  validation {
    condition = alltrue(flatten([
      for k, v in coalesce(var.aad_point_to_site_vpns, {}) : [
        for ck, c in coalesce(v.vnet_connections, {}) : (c.vnet_key != null) != (c.virtual_network_id != null)
      ]
    ]))
    error_message = "Each aad_point_to_site_vpns vnet_connections entry needs exactly one of vnet_key or virtual_network_id."
  }
}

# ======================================================================
# Compute
# ======================================================================

variable "linux_virtual_machines" {
  description = "Linux virtual machines. Each VM gets a generated SSH keypair whose private key is stored in a key vault."
  type = map(object({
    name                = optional(string) # Overrides default naming
    resource_group_name = optional(string)
    location            = optional(string)
    admin_username      = string
    size                = optional(string, "Standard_D2s_v3")

    # Subnet of the primary NIC: "<vnet_key>/<subnet_key>" from var.vnets, or an existing subnet ID
    subnet_key = optional(string)
    subnet_id  = optional(string)

    # Key vault that stores the SSH private key (and passphrase): a key of var.key_vaults or an existing vault ID
    key_vault_key = optional(string)
    key_vault_id  = optional(string)

    # Also generates a random passphrase and stores it next to the private key. The module does
    # not encrypt the key with it; use it if you re-encrypt the key after downloading it.
    generate_ssh_passphrase = optional(bool, false)

    public_ip_enabled             = optional(bool, false)
    private_ip_address_allocation = optional(string, "Dynamic") # Dynamic or Static
    private_ip_address            = optional(string)            # Required when private_ip_address_allocation is Static

    os_disk_size_gb = optional(number, 32)
    os_disk_type    = optional(string, "Premium_LRS") # Standard_LRS, StandardSSD_LRS, Premium_LRS, StandardSSD_ZRS, Premium_ZRS
    # OS disk export controls, patched onto the disk after the VM creates it (azurerm's os_disk
    # block exposes neither property). AllowPrivate also needs os_disk_access_id (a Disk Access resource).
    os_disk_network_access_policy         = optional(string, "DenyAll") # AllowAll, AllowPrivate or DenyAll
    os_disk_public_network_access_enabled = optional(bool, false)
    os_disk_access_id                     = optional(string)

    source_image_reference = optional(object({
      publisher = string
      offer     = string
      sku       = string
      version   = optional(string, "latest")
      }), {
      publisher = "Canonical"
      offer     = "ubuntu-24_04-lts"
      sku       = "server"
    })

    identity = optional(object({
      type         = optional(string, "SystemAssigned") # SystemAssigned, UserAssigned or "SystemAssigned, UserAssigned"
      identity_ids = optional(list(string))
    }), {})

    # Assign the VM to a maintenance configuration: a key of var.maintenance_configurations or an existing ID
    maintenance_configuration_key = optional(string)
    maintenance_configuration_id  = optional(string)

    # NSG created for the VM and associated with its NIC
    nsg_rules = optional(map(object({
      name                         = optional(string) # Defaults to the map key
      priority                     = number
      direction                    = string # Inbound or Outbound
      access                       = string # Allow or Deny
      protocol                     = string # Tcp, Udp, Icmp or *
      source_port_range            = optional(string, "*")
      destination_port_range       = optional(string, "*")
      source_address_prefix        = optional(string) # Defaults to * when source_address_prefixes is not set
      source_address_prefixes      = optional(list(string))
      destination_address_prefix   = optional(string) # Defaults to * when destination_address_prefixes is not set
      destination_address_prefixes = optional(list(string))
      description                  = optional(string)
    })))

    tags = optional(map(string))
  }))
  default = {}

  validation {
    condition = alltrue([
      for vm in coalesce(var.linux_virtual_machines, {}) :
      (vm.subnet_key != null) != (vm.subnet_id != null)
    ])
    error_message = "Each linux_virtual_machines entry must set exactly one of subnet_key or subnet_id."
  }

  validation {
    condition = alltrue([
      for vm in coalesce(var.linux_virtual_machines, {}) :
      (vm.key_vault_key != null) != (vm.key_vault_id != null)
    ])
    error_message = "Each linux_virtual_machines entry must set exactly one of key_vault_key or key_vault_id, so the generated SSH private key is stored in a key vault and not only in Terraform state."
  }

  validation {
    condition = alltrue([
      for vm in coalesce(var.linux_virtual_machines, {}) :
      !(vm.maintenance_configuration_key != null && vm.maintenance_configuration_id != null)
    ])
    error_message = "Set at most one of maintenance_configuration_key or maintenance_configuration_id."
  }

  validation {
    condition = alltrue([
      for vm in coalesce(var.linux_virtual_machines, {}) :
      contains(["AllowAll", "AllowPrivate", "DenyAll"], vm.os_disk_network_access_policy) &&
      (vm.os_disk_network_access_policy != "AllowPrivate" || vm.os_disk_access_id != null)
    ])
    error_message = "os_disk_network_access_policy must be AllowAll, AllowPrivate or DenyAll; AllowPrivate requires os_disk_access_id."
  }
}

variable "windows_virtual_machines" {
  description = "Windows virtual machines. Each VM gets a generated administrator password that is stored in a key vault."
  type = map(object({
    name                = optional(string) # Overrides default naming (max 15 characters unless computer_name is set)
    computer_name       = optional(string) # Max 15 characters; defaults to the VM name
    resource_group_name = optional(string)
    location            = optional(string)
    admin_username      = string
    size                = optional(string, "Standard_D2s_v3")

    # Subnet of the primary NIC: "<vnet_key>/<subnet_key>" from var.vnets, or an existing subnet ID
    subnet_key = optional(string)
    subnet_id  = optional(string)

    # Key vault that stores the administrator password: a key of var.key_vaults or an existing vault ID
    key_vault_key = optional(string)
    key_vault_id  = optional(string)

    public_ip_enabled             = optional(bool, false)
    public_ip_domain_name_label   = optional(string)
    private_ip_address_allocation = optional(string, "Dynamic") # Dynamic or Static
    private_ip_address            = optional(string)            # Required when private_ip_address_allocation is Static

    os_disk_size_gb = optional(number, 127)
    os_disk_type    = optional(string, "StandardSSD_LRS") # Standard_LRS, StandardSSD_LRS, Premium_LRS, StandardSSD_ZRS, Premium_ZRS
    # OS disk export controls, patched onto the disk after the VM creates it (azurerm's os_disk
    # block exposes neither property). AllowPrivate also needs os_disk_access_id (a Disk Access resource).
    os_disk_network_access_policy         = optional(string, "DenyAll") # AllowAll, AllowPrivate or DenyAll
    os_disk_public_network_access_enabled = optional(bool, false)
    os_disk_access_id                     = optional(string)

    source_image_reference = optional(object({
      publisher = string
      offer     = string
      sku       = string
      version   = optional(string, "latest")
      }), {
      publisher = "MicrosoftWindowsServer"
      offer     = "WindowsServer"
      sku       = "2022-Datacenter"
    })

    identity = optional(object({
      type         = optional(string, "SystemAssigned") # SystemAssigned, UserAssigned or "SystemAssigned, UserAssigned"
      identity_ids = optional(list(string))
    }), {})

    # Assign the VM to a maintenance configuration: a key of var.maintenance_configurations or an existing ID
    maintenance_configuration_key = optional(string)
    maintenance_configuration_id  = optional(string)

    # Microsoft Entra ID login (AADLoginForWindows extension). Needs a system-assigned identity.
    # administrators / users are Entra groups (object IDs or display names) granted
    # Virtual Machine Administrator Login / Virtual Machine User Login on the VM.
    entra_id_login = optional(object({
      allowed_aad_groups = optional(list(string))
      administrators     = optional(list(string), [])
      users              = optional(list(string), [])
    }))

    # NSG created for the VM and associated with its NIC
    nsg_rules = optional(map(object({
      name                         = optional(string) # Defaults to the map key
      priority                     = number
      direction                    = string # Inbound or Outbound
      access                       = string # Allow or Deny
      protocol                     = string # Tcp, Udp, Icmp or *
      source_port_range            = optional(string, "*")
      destination_port_range       = optional(string, "*")
      source_address_prefix        = optional(string) # Defaults to * when source_address_prefixes is not set
      source_address_prefixes      = optional(list(string))
      destination_address_prefix   = optional(string) # Defaults to * when destination_address_prefixes is not set
      destination_address_prefixes = optional(list(string))
      description                  = optional(string)
    })))

    tags = optional(map(string))
  }))
  default = {}

  validation {
    condition = alltrue([
      for vm in coalesce(var.windows_virtual_machines, {}) :
      (vm.subnet_key != null) != (vm.subnet_id != null)
    ])
    error_message = "Each windows_virtual_machines entry must set exactly one of subnet_key or subnet_id."
  }

  validation {
    condition = alltrue([
      for vm in coalesce(var.windows_virtual_machines, {}) :
      (vm.key_vault_key != null) != (vm.key_vault_id != null)
    ])
    error_message = "Each windows_virtual_machines entry must set exactly one of key_vault_key or key_vault_id, so the generated administrator password is stored in a key vault and not only in Terraform state."
  }

  validation {
    condition = alltrue([
      for vm in coalesce(var.windows_virtual_machines, {}) :
      !(vm.maintenance_configuration_key != null && vm.maintenance_configuration_id != null)
    ])
    error_message = "Set at most one of maintenance_configuration_key or maintenance_configuration_id."
  }

  validation {
    condition = alltrue([
      for vm in coalesce(var.windows_virtual_machines, {}) :
      contains(["AllowAll", "AllowPrivate", "DenyAll"], vm.os_disk_network_access_policy) &&
      (vm.os_disk_network_access_policy != "AllowPrivate" || vm.os_disk_access_id != null)
    ])
    error_message = "os_disk_network_access_policy must be AllowAll, AllowPrivate or DenyAll; AllowPrivate requires os_disk_access_id."
  }

  validation {
    condition = alltrue([
      for vm in coalesce(var.windows_virtual_machines, {}) :
      vm.entra_id_login == null || strcontains(vm.identity.type, "SystemAssigned")
    ])
    error_message = "entra_id_login requires a SystemAssigned identity on the VM."
  }
}

variable "maintenance_configurations" {
  description = "Maintenance configurations. VMs reference one with `maintenance_configuration_key`."
  type = map(object({
    name                = optional(string) # Overrides default naming
    resource_group_name = optional(string)
    location            = optional(string)
    scope               = optional(string, "InGuestPatch") # Extension, Host, InGuestPatch, OSImage, SQLDB or SQLManagedInstance
    visibility          = optional(string)                 # Custom or Public

    # Maintenance window
    start_date_time      = string           # "YYYY-MM-DD hh:mm"
    expiration_date_time = optional(string) # "YYYY-MM-DD hh:mm"
    duration             = optional(string) # "hh:mm"
    time_zone            = string           # e.g. "W. Europe Standard Time"
    recur_every          = optional(string) # e.g. "Day", "Week Saturday", "Month Second Tuesday"

    # Patch settings, only for scope InGuestPatch
    reboot = optional(string, "IfRequired") # Never, Always or IfRequired
    linux = optional(object({
      classifications_to_include    = optional(list(string)) # Critical, Security, Other
      package_names_mask_to_exclude = optional(list(string))
      package_names_mask_to_include = optional(list(string))
    }))
    windows = optional(object({
      classifications_to_include = optional(list(string)) # Critical, Security, UpdateRollup, FeaturePack, ServicePack, Definition, Tools, Updates
      kb_numbers_to_exclude      = optional(list(string))
      kb_numbers_to_include      = optional(list(string))
    }))

    tags = optional(map(string))
  }))
  default = {}

  validation {
    condition = alltrue([
      for mc in coalesce(var.maintenance_configurations, {}) :
      contains(["Never", "Always", "IfRequired"], mc.reboot)
    ])
    error_message = "reboot must be one of: Never, Always, IfRequired."
  }
}

# ======================================================================
# Data services
# ======================================================================

# ======================================================================
# Data services: PostgreSQL, MySQL, Redis, Managed Redis, Event Hubs
# ======================================================================

variable "postgresql_flexible_servers" {
  description = <<-EOT
    PostgreSQL flexible servers. The generated administrator password is stored in a key vault
    (`key_vault_key` for a vault of this module, or `key_vault_id` for an existing one).
    Network access: public (firewall_rules / allow_firewall_webapp / allow_azure_services), a private endpoint
    (`subnet_key` / `subnet_id`), or VNet integration (`delegated_subnet_key` / `delegated_subnet_id`).
    Read replicas use `create_mode = "Replica"` with `source_server_key` (another entry) or `source_server_id`.
  EOT
  type = map(
    object({
      # Required
      version    = string # 11, 12, 13, 14, 15, 16, 17 or 18
      sku_name   = string # e.g. B_Standard_B1ms (lowest SKU)
      storage_mb = number # min 32768, or one of [32768 65536 131072 262144 524288 1048576 2097152 4193280 4194304 8388608 16777216 33553408]

      # Where to store the generated administrator password (exactly one, except for replicas)
      key_vault_key                      = optional(string) # Key of var.key_vaults
      key_vault_id                       = optional(string) # ID of an existing key vault
      administrator_password_secret_name = optional(string) # Defaults to "<server name>-password"

      # Optional server configuration
      name                          = optional(string) # Overrides default naming
      resource_group_name           = optional(string)
      location                      = optional(string)
      zone                          = optional(string)      # Availability zone, Azure picks one when null
      storage_tier                  = optional(string)      # Defaults to the tier matching storage_mb
      public_network_access_enabled = optional(bool, true)  # Forced to false with VNet integration
      allow_azure_services          = optional(bool, false) # Adds the 0.0.0.0 rule that allows Azure services

      # Private endpoint (subnet "<vnet_key>/<subnet_key>" of var.vnets, or an existing subnet ID)
      subnet_key = optional(string)
      subnet_id  = optional(string)
      # VNet integration: a subnet delegated to Microsoft.DBforPostgreSQL/flexibleServers
      delegated_subnet_key = optional(string)
      delegated_subnet_id  = optional(string)
      # Private DNS zone (privatelink.postgres.database.azure.com for private endpoints,
      # <name>.postgres.database.azure.com or a privatelink zone for VNet integration).
      # Required with VNet integration, optional for private endpoints.
      private_dns_zone_key = optional(string) # Key of var.private_dns_zones
      private_dns_zone_id  = optional(string) # ID of an existing zone

      # High availability configuration
      high_availability = optional(object({
        mode                      = string # "ZoneRedundant" or "SameZone"
        standby_availability_zone = optional(string)
      }))

      maintenance_window = optional(object({
        day_of_week  = optional(number, 0) # 0 = Sunday
        start_hour   = optional(number, 0)
        start_minute = optional(number, 0)
      }))

      # Backup configuration
      geo_redundant_backup_enabled = optional(bool)
      auto_grow_enabled            = optional(bool)
      backup_retention_days        = optional(number, 7)

      # Authentication and security
      administrator_login = optional(string, "pgadmin")
      # Set (to any value, e.g. "generate") to send a separately generated password through the
      # write-only argument instead of the stateful one. Bump administrator_password_wo_version to rotate it.
      administrator_password_wo         = optional(string)
      administrator_password_wo_version = optional(number)            # Defaults to 1 when administrator_password_wo is set
      create_mode                       = optional(string, "Default") # Default, Replica, GeoRestore, PointInTimeRestore, Update
      source_server_key                 = optional(string)            # Replica only: key of another (non-replica) entry
      source_server_id                  = optional(string)            # Replica, GeoRestore or PointInTimeRestore: ID of the source server
      point_in_time_restore_time_in_utc = optional(string)            # PointInTimeRestore only, e.g. 2026-01-01T00:00:00Z
      active_directory_auth_enabled     = optional(bool, false)
      password_auth_enabled             = optional(bool, true)

      # Identity configuration
      identity = optional(object({
        type         = string                 # "SystemAssigned" or "UserAssigned"
        identity_ids = optional(list(string)) # UserAssigned without identity_ids: the module creates the identity
      }))

      diagnostic_settings = optional(map(object({
        name                           = optional(string)
        log_analytics_workspace_key    = optional(string) # Key of var.log_analytics_workspaces
        log_analytics_workspace_id     = optional(string)
        storage_account_id             = optional(string)
        eventhub_namespace             = optional(string)
        eventhub_authorization_rule_id = optional(string)
        log_categories = object({
          PostgreSQLLogs                    = optional(bool)
          PostgreSQLFlexDatabaseXacts       = optional(bool)
          PostgreSQLFlexQueryStoreRuntime   = optional(bool)
          PostgreSQLFlexQueryStoreWaitStats = optional(bool)
          PostgreSQLFlexSessions            = optional(bool)
          PostgreSQLFlexTableStats          = optional(bool)
          AllMetrics                        = optional(bool)
        })
      })))

      # Firewall rules
      allow_firewall_webapp = optional(string) # Key of var.web_apps whose outbound IPs are allowed
      firewall_rules = optional(map(object({
        name             = optional(string)
        start_ip_address = string
        end_ip_address   = string
      })))

      # Databases to create on this server
      databases = optional(map(object({
        name      = optional(string) # Defaults to the map key
        charset   = optional(string, "UTF8")
        collation = optional(string, "en_US.utf8")
      })), {})

      tags = optional(map(string))
    })
  )
  default = {}

  validation {
    condition     = alltrue([for k, v in coalesce(var.postgresql_flexible_servers, {}) : contains(["Default", "Replica", "GeoRestore", "PointInTimeRestore", "Update"], v.create_mode)])
    error_message = "postgresql_flexible_servers[*].create_mode must be one of Default, Replica, GeoRestore, PointInTimeRestore or Update."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.postgresql_flexible_servers, {}) :
      (v.key_vault_key == null) != (v.key_vault_id == null) if v.create_mode != "Replica"
    ])
    error_message = "Each non-replica postgresql_flexible_servers entry must set exactly one of key_vault_key or key_vault_id, so the generated administrator password is stored in a key vault."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.postgresql_flexible_servers, {}) :
      contains(keys(coalesce(var.key_vaults, {})), v.key_vault_key) if v.key_vault_key != null
    ])
    error_message = "postgresql_flexible_servers[*].key_vault_key must match a key in var.key_vaults."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.postgresql_flexible_servers, {}) :
      !(v.subnet_key != null && v.subnet_id != null) &&
      !(v.delegated_subnet_key != null && v.delegated_subnet_id != null) &&
      !((v.subnet_key != null || v.subnet_id != null) && (v.delegated_subnet_key != null || v.delegated_subnet_id != null))
    ])
    error_message = "postgresql_flexible_servers entries may set at most one of subnet_key / subnet_id (private endpoint) or delegated_subnet_key / delegated_subnet_id (VNet integration), not both kinds."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.postgresql_flexible_servers, {}) :
      !(v.private_dns_zone_key != null && v.private_dns_zone_id != null) &&
      (v.delegated_subnet_key == null && v.delegated_subnet_id == null || v.private_dns_zone_key != null || v.private_dns_zone_id != null)
    ])
    error_message = "postgresql_flexible_servers entries may set at most one of private_dns_zone_key or private_dns_zone_id, and VNet integration (delegated_subnet_*) requires one of them."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.postgresql_flexible_servers, {}) :
      contains(keys(coalesce(var.private_dns_zones, {})), v.private_dns_zone_key) if v.private_dns_zone_key != null
    ])
    error_message = "postgresql_flexible_servers[*].private_dns_zone_key must match a key in var.private_dns_zones."
  }

  validation {
    condition = alltrue(flatten([
      for k, v in coalesce(var.postgresql_flexible_servers, {}) : [
        for s in [v.subnet_key, v.delegated_subnet_key] : contains(keys(local.vnet_subnets), s) if s != null
      ]
    ]))
    error_message = "postgresql_flexible_servers[*].subnet_key and delegated_subnet_key must be \"<vnet_key>/<subnet_key>\" of a subnet in var.vnets."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.postgresql_flexible_servers, {}) :
      v.create_mode == "Replica" ? (
        (v.source_server_key == null) != (v.source_server_id == null) &&
        (v.source_server_key == null || try(coalesce(var.postgresql_flexible_servers, {})[v.source_server_key].create_mode != "Replica", false))
      ) : v.source_server_key == null
    ])
    error_message = "Replica postgresql_flexible_servers entries must set exactly one of source_server_key (a non-replica entry of this map) or source_server_id; source_server_key is only valid for replicas."
  }
}

variable "mysql_flexible_servers" {
  description = <<-EOT
    MySQL flexible servers. The generated administrator password is stored in a key vault
    (`key_vault_key` for a vault of this module, or `key_vault_id` for an existing one).
    Network access: public (firewall_rules / allow_firewall_webapp / allow_azure_services), a private endpoint
    (`subnet_key` / `subnet_id`), or VNet integration (`delegated_subnet_key` / `delegated_subnet_id`).
  EOT
  type = map(object({
    # Required
    version  = string # 5.7 or 8.0.21
    sku_name = string # e.g. B_Standard_B1ms

    # Where to store the generated administrator password (exactly one)
    key_vault_key                      = optional(string) # Key of var.key_vaults
    key_vault_id                       = optional(string) # ID of an existing key vault
    administrator_password_secret_name = optional(string) # Defaults to "<server name>-password"

    name                          = optional(string) # Overrides default naming
    resource_group_name           = optional(string)
    location                      = optional(string)
    administrator_login           = optional(string, "mysqladmin")
    zone                          = optional(string)
    public_network_access_enabled = optional(bool, true)  # Ignored with VNet integration
    allow_azure_services          = optional(bool, false) # Adds the 0.0.0.0 rule that allows Azure services
    geo_redundant_backup_enabled  = optional(bool, false)
    backup_retention_days         = optional(number) # 1-35, Azure default 7

    storage = optional(object({
      size_gb            = optional(number, 20)
      auto_grow_enabled  = optional(bool, true)
      io_scaling_enabled = optional(bool, true)
      iops               = optional(number) # Only when io_scaling_enabled is false
    }), {})

    high_availability = optional(object({
      mode                      = string # "ZoneRedundant" or "SameZone"
      standby_availability_zone = optional(string)
    }))

    maintenance_window = optional(object({
      day_of_week  = optional(number, 0) # 0 = Sunday
      start_hour   = optional(number, 0)
      start_minute = optional(number, 0)
    }))

    # Private endpoint (subnet "<vnet_key>/<subnet_key>" of var.vnets, or an existing subnet ID)
    subnet_key = optional(string)
    subnet_id  = optional(string)
    # VNet integration: a subnet delegated to Microsoft.DBforMySQL/flexibleServers
    delegated_subnet_key = optional(string)
    delegated_subnet_id  = optional(string)
    # Private DNS zone (privatelink.mysql.database.azure.com). Required with VNet integration.
    private_dns_zone_key = optional(string) # Key of var.private_dns_zones
    private_dns_zone_id  = optional(string) # ID of an existing zone

    identity = optional(object({
      identity_ids = optional(list(string)) # Without identity_ids the module creates a user-assigned identity
    }))

    allow_firewall_webapp = optional(string) # Key of var.web_apps whose outbound IPs are allowed
    firewall_rules = optional(map(object({
      name             = optional(string)
      start_ip_address = string
      end_ip_address   = string
    })))

    diagnostic_settings = optional(map(object({
      name                           = optional(string)
      log_analytics_workspace_key    = optional(string) # Key of var.log_analytics_workspaces
      log_analytics_workspace_id     = optional(string)
      storage_account_id             = optional(string)
      eventhub_namespace             = optional(string)
      eventhub_authorization_rule_id = optional(string)
      log_categories = object({
        MySqlAuditLogs = optional(bool)
        MySqlSlowLogs  = optional(bool)
        AllMetrics     = optional(bool)
      })
    })))

    databases = optional(map(object({
      name      = optional(string) # Defaults to the map key
      charset   = optional(string, "utf8mb3")
      collation = optional(string, "utf8mb3_general_ci")
    })), {})

    tags = optional(map(string))
  }))
  default = {}

  validation {
    condition     = alltrue([for k, v in coalesce(var.mysql_flexible_servers, {}) : (v.key_vault_key == null) != (v.key_vault_id == null)])
    error_message = "Each mysql_flexible_servers entry must set exactly one of key_vault_key or key_vault_id, so the generated administrator password is stored in a key vault."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.mysql_flexible_servers, {}) :
      contains(keys(coalesce(var.key_vaults, {})), v.key_vault_key) if v.key_vault_key != null
    ])
    error_message = "mysql_flexible_servers[*].key_vault_key must match a key in var.key_vaults."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.mysql_flexible_servers, {}) :
      !(v.subnet_key != null && v.subnet_id != null) &&
      !(v.delegated_subnet_key != null && v.delegated_subnet_id != null) &&
      !((v.subnet_key != null || v.subnet_id != null) && (v.delegated_subnet_key != null || v.delegated_subnet_id != null))
    ])
    error_message = "mysql_flexible_servers entries may set at most one of subnet_key / subnet_id (private endpoint) or delegated_subnet_key / delegated_subnet_id (VNet integration), not both kinds."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.mysql_flexible_servers, {}) :
      !(v.private_dns_zone_key != null && v.private_dns_zone_id != null) &&
      (v.delegated_subnet_key == null && v.delegated_subnet_id == null || v.private_dns_zone_key != null || v.private_dns_zone_id != null)
    ])
    error_message = "mysql_flexible_servers entries may set at most one of private_dns_zone_key or private_dns_zone_id, and VNet integration (delegated_subnet_*) requires one of them."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.mysql_flexible_servers, {}) :
      contains(keys(coalesce(var.private_dns_zones, {})), v.private_dns_zone_key) if v.private_dns_zone_key != null
    ])
    error_message = "mysql_flexible_servers[*].private_dns_zone_key must match a key in var.private_dns_zones."
  }

  validation {
    condition = alltrue(flatten([
      for k, v in coalesce(var.mysql_flexible_servers, {}) : [
        for s in [v.subnet_key, v.delegated_subnet_key] : contains(keys(local.vnet_subnets), s) if s != null
      ]
    ]))
    error_message = "mysql_flexible_servers[*].subnet_key and delegated_subnet_key must be \"<vnet_key>/<subnet_key>\" of a subnet in var.vnets."
  }
}

variable "redis_cache_servers" {
  description = "Azure Cache for Redis instances. Access keys are disabled by default; grant access with Entra ID (web_app_identity_integrations, data_access_policy_assignments)."
  type = map(object({
    sku_name = string # Basic, Standard or Premium
    capacity = number # 0-6 (C family), 1-5 (P family)
    family   = string # C (Basic/Standard) or P (Premium)

    name                                    = optional(string) # Overrides default naming
    resource_group_name                     = optional(string)
    location                                = optional(string)
    redis_version                           = optional(string) # Azure default when null
    zones                                   = optional(list(string))
    minimum_tls_version                     = optional(string, "1.2")
    access_keys_authentication_enabled      = optional(bool, false)
    active_directory_authentication_enabled = optional(bool, true)
    public_network_access_enabled           = optional(bool, true)

    # Private endpoint (subnet "<vnet_key>/<subnet_key>" of var.vnets, or an existing subnet ID)
    subnet_key           = optional(string)
    subnet_id            = optional(string)
    private_dns_zone_key = optional(string) # Key of var.private_dns_zones (privatelink.redis.cache.windows.net)
    private_dns_zone_id  = optional(string) # ID of an existing zone

    # Keys of var.web_apps whose system-assigned identity gets the "Data Owner" access policy
    web_app_identity_integrations = optional(list(string))
    # Other Entra principals with a data access policy
    data_access_policy_assignments = optional(map(object({
      object_id          = string
      object_id_alias    = optional(string)               # Defaults to the map key
      access_policy_name = optional(string, "Data Owner") # Data Owner, Data Contributor or Data Reader
    })), {})

    allow_firewall_webapp = optional(string) # Key of var.web_apps whose outbound IPs are allowed
    firewall_rules = optional(map(object({
      name             = optional(string) # Letters, digits and underscores only
      start_ip_address = string
      end_ip_address   = string
    })))

    patch_schedule = optional(object({
      day_of_week        = string           # Monday ... Sunday, Everyday, Weekend
      start_hour_utc     = optional(number) # 0-23
      maintenance_window = optional(string) # ISO 8601 duration, Azure default PT5H
    }))

    diagnostic_settings = optional(map(object({
      name                           = optional(string)
      log_analytics_workspace_key    = optional(string) # Key of var.log_analytics_workspaces
      log_analytics_workspace_id     = optional(string)
      storage_account_id             = optional(string)
      eventhub_namespace             = optional(string)
      eventhub_authorization_rule_id = optional(string)
      log_categories = object({
        ConnectedClientList           = optional(bool)
        MSEntraAuthenticationAuditLog = optional(bool)
        AllMetrics                    = optional(bool)
      })
    })))

    tags = optional(map(string))
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in coalesce(var.redis_cache_servers, {}) :
      !(v.subnet_key != null && v.subnet_id != null) && !(v.private_dns_zone_key != null && v.private_dns_zone_id != null)
    ])
    error_message = "redis_cache_servers entries may set at most one of subnet_key or subnet_id, and at most one of private_dns_zone_key or private_dns_zone_id."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.redis_cache_servers, {}) :
      contains(keys(coalesce(var.private_dns_zones, {})), v.private_dns_zone_key) if v.private_dns_zone_key != null
    ])
    error_message = "redis_cache_servers[*].private_dns_zone_key must match a key in var.private_dns_zones."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.redis_cache_servers, {}) :
      contains(keys(local.vnet_subnets), v.subnet_key) if v.subnet_key != null
    ])
    error_message = "redis_cache_servers[*].subnet_key must be \"<vnet_key>/<subnet_key>\" of a subnet in var.vnets."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.redis_cache_servers, {}) :
      v.access_keys_authentication_enabled || v.active_directory_authentication_enabled
    ])
    error_message = "redis_cache_servers entries with access_keys_authentication_enabled = false need active_directory_authentication_enabled = true."
  }
}

variable "managed_redis_clusters" {
  description = "Azure Managed Redis clusters. Public network access is disabled by default; reach them through a private endpoint."
  type = map(object({
    name                      = optional(string) # Overrides default naming
    resource_group_name       = optional(string)
    location                  = optional(string)
    sku_name                  = optional(string, "Balanced_B0")
    high_availability_enabled = optional(bool)               # Azure default true
    public_network_access     = optional(string, "Disabled") # Enabled or Disabled

    # Private endpoint (subnet "<vnet_key>/<subnet_key>" of var.vnets, or an existing subnet ID)
    subnet_key           = optional(string)
    subnet_id            = optional(string)
    private_dns_zone_key = optional(string) # Key of var.private_dns_zones (privatelink.redis.azure.net)
    private_dns_zone_id  = optional(string) # ID of an existing zone

    # Where to store the access keys when default_database.access_keys_authentication_enabled is true
    key_vault_key = optional(string) # Key of var.key_vaults
    key_vault_id  = optional(string) # ID of an existing key vault

    default_database = optional(object({
      access_keys_authentication_enabled            = optional(bool, false)
      client_protocol                               = optional(string, "Encrypted") # Encrypted or Plaintext
      clustering_policy                             = optional(string, "EnterpriseCluster")
      eviction_policy                               = optional(string, "NoEviction")
      persistence_redis_database_backup_frequency   = optional(string, "1h") # 1h, 6h or 12h; null to disable RDB
      persistence_append_only_file_backup_frequency = optional(string)       # 1s; exclusive with RDB persistence
      geo_replication_group_name                    = optional(string)
    }), {})

    diagnostic_settings = optional(map(object({
      name                           = optional(string)
      log_analytics_workspace_key    = optional(string) # Key of var.log_analytics_workspaces
      log_analytics_workspace_id     = optional(string)
      storage_account_id             = optional(string)
      eventhub_namespace             = optional(string)
      eventhub_authorization_rule_id = optional(string)
      log_categories = object({
        ConnectionEvents = optional(bool) # Audit logs, sent through a second setting on the default database
        AllMetrics       = optional(bool)
      })
    })))

    tags = optional(map(string))
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in coalesce(var.managed_redis_clusters, {}) :
      v.default_database.access_keys_authentication_enabled ? (v.key_vault_key == null) != (v.key_vault_id == null) : true
    ])
    error_message = "managed_redis_clusters entries with default_database.access_keys_authentication_enabled = true must set exactly one of key_vault_key or key_vault_id to store the access keys."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.managed_redis_clusters, {}) :
      contains(keys(coalesce(var.key_vaults, {})), v.key_vault_key) if v.key_vault_key != null
    ])
    error_message = "managed_redis_clusters[*].key_vault_key must match a key in var.key_vaults."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.managed_redis_clusters, {}) :
      !(v.subnet_key != null && v.subnet_id != null) && !(v.private_dns_zone_key != null && v.private_dns_zone_id != null)
    ])
    error_message = "managed_redis_clusters entries may set at most one of subnet_key or subnet_id, and at most one of private_dns_zone_key or private_dns_zone_id."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.managed_redis_clusters, {}) :
      contains(keys(coalesce(var.private_dns_zones, {})), v.private_dns_zone_key) if v.private_dns_zone_key != null
    ])
    error_message = "managed_redis_clusters[*].private_dns_zone_key must match a key in var.private_dns_zones."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.managed_redis_clusters, {}) :
      contains(keys(local.vnet_subnets), v.subnet_key) if v.subnet_key != null
    ])
    error_message = "managed_redis_clusters[*].subnet_key must be \"<vnet_key>/<subnet_key>\" of a subnet in var.vnets."
  }
}

variable "event_hub_namespaces" {
  description = "Event Hubs namespaces, each with its event hubs."
  type = map(object({
    sku      = optional(string, "Standard") # Basic, Standard or Premium
    capacity = optional(number, 1)          # Throughput / processing units

    name                          = optional(string) # Overrides default naming
    resource_group_name           = optional(string)
    location                      = optional(string)
    auto_inflate_enabled          = optional(bool, false) # Standard only
    maximum_throughput_units      = optional(number)      # Required with auto_inflate_enabled
    local_authentication_enabled  = optional(bool, true)  # SAS keys
    public_network_access_enabled = optional(bool, true)
    minimum_tls_version           = optional(string, "1.2")

    # Private endpoint (subnet "<vnet_key>/<subnet_key>" of var.vnets, or an existing subnet ID). Standard or Premium.
    subnet_key           = optional(string)
    subnet_id            = optional(string)
    private_dns_zone_key = optional(string) # Key of var.private_dns_zones (privatelink.servicebus.windows.net)
    private_dns_zone_id  = optional(string) # ID of an existing zone

    event_hubs = optional(map(object({
      name              = optional(string) # Overrides default naming
      partition_count   = number
      cleanup_policy    = optional(string, "Delete") # Delete or Compact
      message_retention = optional(number, 1)        # Days; becomes retention_time_in_hours (Delete) or tombstone_retention_time_in_hours (Compact)
    })), {})

    tags = optional(map(string))
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in coalesce(var.event_hub_namespaces, {}) :
      !(v.subnet_key != null && v.subnet_id != null) && !(v.private_dns_zone_key != null && v.private_dns_zone_id != null)
    ])
    error_message = "event_hub_namespaces entries may set at most one of subnet_key or subnet_id, and at most one of private_dns_zone_key or private_dns_zone_id."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.event_hub_namespaces, {}) :
      contains(keys(coalesce(var.private_dns_zones, {})), v.private_dns_zone_key) if v.private_dns_zone_key != null
    ])
    error_message = "event_hub_namespaces[*].private_dns_zone_key must match a key in var.private_dns_zones."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.event_hub_namespaces, {}) :
      contains(keys(local.vnet_subnets), v.subnet_key) if v.subnet_key != null
    ])
    error_message = "event_hub_namespaces[*].subnet_key must be \"<vnet_key>/<subnet_key>\" of a subnet in var.vnets."
  }

  validation {
    condition = alltrue(flatten([
      for k, v in coalesce(var.event_hub_namespaces, {}) : [
        for hk, h in coalesce(v.event_hubs, {}) : contains(["delete", "compact"], lower(h.cleanup_policy))
      ]
    ]))
    error_message = "event_hub_namespaces[*].event_hubs[*].cleanup_policy must be Delete or Compact."
  }
}

# ======================================================================
# App Service
# ======================================================================

# ======================================================================
# App Service: plans, Linux web apps, Linux function apps, certificates,
# static web apps and logic apps
# ======================================================================

variable "app_service_plans" {
  description = "App Service plans. Web apps and function apps attach to a plan by its map key."
  type = map(object({
    sku                      = string           # e.g. B1, P1v3, EP1, Y1
    os_type                  = string           # Linux, Windows or WindowsContainer. Only Linux plans host the module's web/function apps
    worker_count             = optional(number) # Number of instances
    key                      = optional(string) # Inserted in the default name: <project>-<key>-farm-<env>-<location>. Without it the name is <project>-farm-<env>-<location>
    name                     = optional(string) # Overrides the default name
    resource_group_name      = optional(string)
    location                 = optional(string) # Apps on the plan are deployed in the plan's location
    zone_balancing_enabled   = optional(bool, false)
    per_site_scaling_enabled = optional(bool, false)
    tags                     = optional(map(string))
  }))
  default = {}
}

variable "webapp_ssl_certificates" {
  description = "Certificates imported from key vaults into App Service, per location (location => certificate key => settings). Web app custom_domains reference them by certificate key (or \"<location>.<certificate key>\")."
  type = object({
    locations = map(map(object({
      # Use secret_name (recommended: follows certificate renewals) or certificate_name (imports the PFX once), not both
      secret_name      = optional(string)
      certificate_name = optional(string)
      # The vault holding the certificate: key_vault_key for a vault from var.key_vaults, or key_vault_id for an existing one
      key_vault_key = optional(string)
      key_vault_id  = optional(string)
      name          = optional(string) # Overrides the default name <certificate key>-<location>
      tags          = optional(map(string))
    })))
  })
  default = {
    locations = {}
  }

  validation {
    condition = alltrue(flatten([
      for location, certs in try(var.webapp_ssl_certificates.locations, {}) : [
        for k, c in certs : (c.secret_name != null) != (c.certificate_name != null) && (c.key_vault_key != null) != (c.key_vault_id != null)
      ]
    ]))
    error_message = "Each webapp_ssl_certificates entry needs exactly one of secret_name / certificate_name and exactly one of key_vault_key / key_vault_id."
  }
}

variable "web_apps" {
  description = "Linux web apps (azurerm_linux_web_app), keyed by a caller-chosen key. Each app attaches to an entry of var.app_service_plans with os_type Linux."
  type = map(object({
    # ---------------- Naming and placement ----------------
    key                 = optional(string) # Replaces the map key in the default name <project>-<key>-<env>-<location>
    name                = optional(string) # Overrides the default name
    resource_group_name = optional(string)
    app_service_plan    = string # Key in var.app_service_plans. The app is deployed in the plan's location

    # ---------------- App settings ----------------
    app_settings = optional(map(string), {})
    # Key vault references. The map key only identifies the entry. Each entry grants the app's
    # SystemAssigned identity "Key Vault Secrets User" on the vault. With both maps empty, only the
    # role is granted (for apps reading the vault through an SDK).
    app_settings_from_key_vault = optional(map(object({
      key_vault_key = optional(string)          # Vault from var.key_vaults
      key_vault_id  = optional(string)          # Existing vault
      app_settings  = optional(map(string), {}) # Env var name => secret name, always the latest version (App Service refreshes references within 24h)
      # Env var name => { secret name, optional pinned version }. Changing a pinned version restarts the app and refetches immediately
      secrets = optional(map(object({
        name    = string
        version = optional(string)
      })), {})
    })), {})
    # User-assigned identity used to resolve key vault references (default: SystemAssigned)
    key_vault_reference_identity_id = optional(string)

    # ---------------- Custom domains ----------------
    # Domain => certificate. key_vault_certificate is a certificate key from var.webapp_ssl_certificates;
    # app_service_managed_certificate = true creates a free App Service managed certificate instead.
    custom_domains = optional(map(object({
      key_vault_certificate           = optional(string)
      app_service_managed_certificate = optional(bool)
    })))

    # ---------------- Switches ----------------
    enabled                                  = optional(bool, true)
    https_only                               = optional(bool, true)
    client_affinity_enabled                  = optional(bool, false)
    ftp_publish_basic_authentication_enabled = optional(bool, false)
    public_network_access_enabled            = optional(bool, true)

    # ---------------- VNet integration (outbound) ----------------
    subnet_key = optional(string) # "<vnet_key>/<subnet_key>" from var.vnets; the subnet must be delegated to Microsoft.Web/serverFarms
    subnet_id  = optional(string) # Existing subnet

    # ---------------- Application Insights ----------------
    # Sets APPLICATIONINSIGHTS_CONNECTION_STRING
    application_insights_key = optional(string) # Application Insights from this module
    application_insights_id  = optional(string) # Existing Application Insights resource ID

    # ---------------- Site config ----------------
    site_config = optional(object({
      always_on                               = optional(bool, true)
      worker_count                            = optional(number)
      ftps_state                              = optional(string, "Disabled")
      http2_enabled                           = optional(bool, true)
      health_check_path                       = optional(string)
      health_check_eviction_time_in_min       = optional(number)
      use_32_bit_worker                       = optional(bool)
      use_32_bit_worker_process               = optional(bool)   # Alias of use_32_bit_worker
      ip_restriction_default_action           = optional(string) # Default: Deny when allow_front_door_access_restriction_front_door_id is set, else Allow
      scm_ip_restriction_default_action       = optional(string, "Allow")
      vnet_route_all_enabled                  = optional(bool)
      websockets_enabled                      = optional(bool, false)
      app_command_line                        = optional(string)
      container_registry_use_managed_identity = optional(bool, false) # Pull images with the app's identity; grants AcrPull when the registry is known (acr_id / container_registry_key)
      local_mysql_enabled                     = optional(bool, false)
      cors = optional(object({
        allowed_origins     = list(string)
        support_credentials = optional(bool, false)
      }))
    }), {})

    # ---------------- Identity ----------------
    identity = optional(object({
      type         = string                 # "SystemAssigned", "UserAssigned", or "SystemAssigned, UserAssigned"
      identity_ids = optional(list(string)) # Required if UserAssigned is included
    }))

    # ---------------- Application stack ----------------
    application_stack = optional(object({
      # Code
      php_version         = optional(string)
      java_version        = optional(string)
      node_version        = optional(string)
      python_version      = optional(string)
      dotnet_version      = optional(string)
      dotnet_core_version = optional(string) # Only used to derive the GitHub Actions runtime
      # Container image
      docker_image_name   = optional(string) # "<image>:<tag>"
      docker_registry_url = optional(string) # Defaults to the login server of container_registry_key
      # Registry of the image, used for the AcrPull role, the continuous-deployment webhook and the portal link tag
      container_registry_key = optional(string) # Container registry from this module
      acr_id                 = optional(string) # Existing registry resource ID
      acr_location           = optional(string) # Set when the existing registry is in another subscription: the webhook is skipped (see output linux_web_app_acr_webhook_uris)
      continuous_deployment  = optional(bool)   # Sets DOCKER_ENABLE_CI and creates a registry webhook
    }), {})

    # ---------------- Deployment source ----------------
    source_control = optional(object({
      repo_url               = string
      branch                 = optional(string)
      use_manual_integration = optional(bool, false)
      type                   = optional(string) # "GitHub" also creates a user-assigned identity with a GitHub OIDC federated credential and Website Contributor on the app
      # Source control token (subscription-wide, one per type) read from a key vault secret
      token = optional(object({
        type                     = string # "GitHub", "AzureDevOps", "Bitbucket", "GitLab"
        secret_name              = string
        key_vault_key            = optional(string) # Vault from var.key_vaults
        key_vault_id             = optional(string) # Existing vault
        key_vault_name           = optional(string) # Existing vault in this subscription, by name ...
        key_vault_resource_group = optional(string) # ... and resource group
      }))
      github_action_configuration = optional(object({
        generate_workflow_file = optional(bool, false)
        container_configuration = optional(object({
          image_name   = string
          registry_url = string
        }))
      }))
    }))

    # ---------------- Health ----------------
    autoheal = optional(object({
      action = object({
        action_type                    = string # "Recycle", "Log", or "CustomAction"
        minimum_process_execution_time = optional(string)
      })
      trigger = object({
        # Status-code based trigger
        count             = number
        interval          = string
        status_code_range = string # e.g. "400-499" or "500-599"
        sub_status        = optional(number, 0)
        win32_status_code = optional(number, 0)
      })
    }))
    alert_rules = optional(object({
      resource_health = optional(object({
        enabled          = optional(bool, true)
        action_group_key = optional(string) # Action group from this module
        action_group_id  = optional(string) # Existing action group
      }))
      # Log query alert on AppServicePlatformLogs (needs diagnostic settings sending AppServicePlatformLogs to the workspace)
      container_failures = optional(object({
        enabled                     = optional(bool, true)
        action_group_key            = optional(string)
        action_group_id             = optional(string)
        log_analytics_workspace_key = optional(string)
        log_analytics_workspace_id  = optional(string)
      }))
    }))

    # ---------------- Logs ----------------
    logs = optional(object({
      detailed_error_messages = optional(bool)
      failed_request_tracing  = optional(bool)
      http_logs = optional(object({
        azure_blob_storage = optional(object({
          retention_in_days = optional(number) # 0 means no retention
          sas_url           = string
        }))
        file_system = optional(object({
          retention_in_days = number
          retention_in_mb   = number
        }))
      }))
      application_logs = optional(object({
        azure_blob_storage = optional(object({
          level             = string # Error, Warning, Information, Verbose or Off
          retention_in_days = number
          sas_url           = string
        }))
        file_system_level = string # Off, Verbose, Information, Warning or Error
      }))
    }))
    diagnostic_settings = optional(map(object({
      name                           = optional(string)
      log_analytics_workspace_key    = optional(string)
      log_analytics_workspace_id     = optional(string)
      storage_account_id             = optional(string)
      eventhub_namespace             = optional(string) # Passed to eventhub_name
      eventhub_authorization_rule_id = optional(string)
      log_categories = object({
        AppServiceHTTPLogs               = optional(bool)
        AppServiceConsoleLogs            = optional(bool)
        AppServiceAppLogs                = optional(bool) # Only for ASP.NET (Windows) and Java SE & Tomcat (Linux)
        AppServiceAntivirusScanAuditLogs = optional(bool)
        AppServiceAuditLogs              = optional(bool)
        AppServicePlatformLogs           = optional(bool)
        AppServiceIPSecAuditLogs         = optional(bool)
        AllMetrics                       = optional(bool)
      })
    })))

    # ---------------- Access restrictions ----------------
    # Creates a priority 100 rule allowing only this Front Door (X-Azure-FDID header)
    allow_front_door_access_restriction_front_door_id = optional(string)
    custom_ip_restrictions = optional(list(object({
      name                      = string
      action                    = string
      priority                  = number
      ip_address                = optional(string)
      service_tag               = optional(string)
      description               = optional(string)
      virtual_network_subnet_id = optional(string)
      headers = optional(list(object({
        x_azure_fdid      = list(string)
        x_fd_health_probe = list(string)
        x_forwarded_for   = list(string)
        x_forwarded_host  = list(string)
      })))
    })))

    tags = optional(map(string))
  }))
  default = {}

  validation {
    condition     = alltrue([for k, v in coalesce(var.web_apps, {}) : contains(keys(coalesce(var.app_service_plans, {})), v.app_service_plan)])
    error_message = "Each web_apps entry's app_service_plan must be a key of var.app_service_plans."
  }
  validation {
    condition     = alltrue([for k, v in coalesce(var.web_apps, {}) : !(v.subnet_key != null && v.subnet_id != null)])
    error_message = "web_apps: set at most one of subnet_key / subnet_id."
  }
  validation {
    condition     = alltrue([for k, v in coalesce(var.web_apps, {}) : !(v.application_insights_key != null && v.application_insights_id != null)])
    error_message = "web_apps: set at most one of application_insights_key / application_insights_id."
  }
  validation {
    condition     = alltrue([for k, v in coalesce(var.web_apps, {}) : !(v.application_stack.acr_id != null && v.application_stack.container_registry_key != null)])
    error_message = "web_apps: set at most one of application_stack.acr_id / application_stack.container_registry_key."
  }
  validation {
    condition = alltrue(flatten([
      for k, v in coalesce(var.web_apps, {}) : [
        for rk, r in v.app_settings_from_key_vault : (r.key_vault_key != null) != (r.key_vault_id != null)
      ]
    ]))
    error_message = "web_apps: each app_settings_from_key_vault entry needs exactly one of key_vault_key / key_vault_id."
  }
  validation {
    condition = alltrue([
      for k, v in coalesce(var.web_apps, {}) :
      v.identity != null && contains(["SystemAssigned", "SystemAssigned, UserAssigned"], try(v.identity.type, ""))
      if length(v.app_settings_from_key_vault) > 0
    ])
    error_message = "web_apps: app_settings_from_key_vault needs identity.type \"SystemAssigned\" or \"SystemAssigned, UserAssigned\" (the role is granted to the SystemAssigned identity)."
  }
  validation {
    condition = alltrue([
      for k, v in coalesce(var.web_apps, {}) :
      length([for x in [v.source_control.token.key_vault_key, v.source_control.token.key_vault_id, v.source_control.token.key_vault_name] : x if x != null]) == 1 &&
      (v.source_control.token.key_vault_name == null || v.source_control.token.key_vault_resource_group != null)
      if try(v.source_control.token, null) != null
    ])
    error_message = "web_apps: source_control.token needs exactly one of key_vault_key, key_vault_id or key_vault_name (+ key_vault_resource_group)."
  }
  validation {
    condition = length([for k, v in coalesce(var.web_apps, {}) : v.source_control.token.type if try(v.source_control.token, null) != null]) == length(distinct([for k, v in coalesce(var.web_apps, {}) : v.source_control.token.type if try(v.source_control.token, null) != null]))
    # azurerm_source_control_token is a subscription-wide singleton per type
    error_message = "web_apps: at most one web app may declare a source_control.token of each type (the token is shared by the whole subscription)."
  }
  validation {
    condition = alltrue(flatten([
      for k, v in coalesce(var.web_apps, {}) : [
        for r in [try(v.alert_rules.resource_health, null), try(v.alert_rules.container_failures, null)] :
        try((r.action_group_key != null) != (r.action_group_id != null), true)
      ]
    ]))
    error_message = "web_apps: each alert rule needs exactly one of action_group_key / action_group_id."
  }
}

variable "function_apps" {
  description = "Linux function apps (azurerm_linux_function_app), keyed by a caller-chosen key. Each app attaches to an entry of var.app_service_plans with os_type Linux and needs a storage account."
  type = map(object({
    # ---------------- Naming and placement ----------------
    key                 = optional(string) # Replaces the map key in the default name <project>-<key>-<env>-<location>
    name                = optional(string) # Overrides the default name
    resource_group_name = optional(string)
    app_service_plan    = string # Key in var.app_service_plans

    # ---------------- Storage (required by the Functions runtime) ----------------
    storage_account_key           = optional(string)      # Storage account from var.storage_accounts
    storage_account_id            = optional(string)      # Existing storage account
    storage_uses_managed_identity = optional(bool, false) # Use the app's identity instead of the access key (grant it storage roles yourself)

    # ---------------- Runtime ----------------
    functions_extension_version                    = optional(string) # Provider default ~4
    builtin_logging_enabled                        = optional(bool)
    webdeploy_publish_basic_authentication_enabled = optional(bool, false)
    client_certificate_mode                        = optional(string, "Required")

    # ---------------- App settings ----------------
    app_settings = optional(map(string), {})
    # Same shape and behavior as web_apps.app_settings_from_key_vault
    app_settings_from_key_vault = optional(map(object({
      key_vault_key = optional(string)
      key_vault_id  = optional(string)
      app_settings  = optional(map(string), {})
      secrets = optional(map(object({
        name    = string
        version = optional(string)
      })), {})
    })), {})
    key_vault_reference_identity_id = optional(string)
    sticky_settings = optional(object({
      app_setting_names       = list(string)
      connection_string_names = optional(list(string))
    }))

    # ---------------- Switches ----------------
    enabled                                  = optional(bool, true)
    https_only                               = optional(bool, true)
    ftp_publish_basic_authentication_enabled = optional(bool, false)
    public_network_access_enabled            = optional(bool, true)

    # ---------------- VNet integration (outbound) ----------------
    subnet_key = optional(string) # "<vnet_key>/<subnet_key>"
    subnet_id  = optional(string)

    # ---------------- Application Insights ----------------
    application_insights_key = optional(string)
    application_insights_id  = optional(string)

    # ---------------- Site config ----------------
    site_config = optional(object({
      always_on                               = optional(bool) # Must stay false/unset on Consumption (Y1) plans
      worker_count                            = optional(number, 1)
      ftps_state                              = optional(string, "Disabled")
      http2_enabled                           = optional(bool, true)
      health_check_path                       = optional(string)
      health_check_eviction_time_in_min       = optional(number)
      use_32_bit_worker                       = optional(bool, false)
      ip_restriction_default_action           = optional(string) # Default: Deny when allow_front_door_access_restriction_front_door_id is set, else Allow
      scm_ip_restriction_default_action       = optional(string, "Allow")
      vnet_route_all_enabled                  = optional(bool)
      websockets_enabled                      = optional(bool, false)
      app_command_line                        = optional(string)
      container_registry_use_managed_identity = optional(bool, false)
      cors = optional(object({
        allowed_origins     = list(string)
        support_credentials = optional(bool, false)
      }))
      app_service_logs = optional(object({
        disk_quota_mb         = number
        retention_period_days = number
      }))
    }), {})

    identity = optional(object({
      type         = string
      identity_ids = optional(list(string))
    }))

    # ---------------- Application stack ----------------
    application_stack = optional(object({
      java_version                = optional(string)
      node_version                = optional(string)
      python_version              = optional(string)
      dotnet_version              = optional(string)
      powershell_core_version     = optional(string)
      use_dotnet_isolated_runtime = optional(bool)
      use_custom_runtime          = optional(bool)
      docker_image_name           = optional(string) # "<image>:<tag>" (tag defaults to latest)
      docker_registry_url         = optional(string) # Defaults to the login server of container_registry_key
      container_registry_key      = optional(string) # Registry from this module (portal link tag, default registry URL)
      acr_id                      = optional(string) # Existing registry (portal link tag)
      continuous_deployment       = optional(bool)   # Sets DOCKER_ENABLE_CI
    }), {})

    # ---------------- Deployment ----------------
    zip_deploy = optional(object({
      file_path = optional(string) # Local zip file
      url       = optional(string) # URL of a zip package
    }))
    source_control = optional(object({
      repo_url               = string
      branch                 = optional(string)
      use_manual_integration = optional(bool, false)
    }))

    diagnostic_settings = optional(map(object({
      name                           = optional(string)
      log_analytics_workspace_key    = optional(string)
      log_analytics_workspace_id     = optional(string)
      storage_account_id             = optional(string)
      eventhub_namespace             = optional(string)
      eventhub_authorization_rule_id = optional(string)
      log_categories = object({
        FunctionAppLogs          = optional(bool)
        AppServiceHTTPLogs       = optional(bool)
        AppServiceConsoleLogs    = optional(bool)
        AppServiceAppLogs        = optional(bool)
        AppServiceAuditLogs      = optional(bool)
        AppServicePlatformLogs   = optional(bool)
        AppServiceIPSecAuditLogs = optional(bool)
        AllMetrics               = optional(bool)
      })
    })))

    allow_front_door_access_restriction_front_door_id = optional(string)
    custom_ip_restrictions = optional(list(object({
      name                      = string
      action                    = string
      priority                  = number
      ip_address                = optional(string)
      service_tag               = optional(string)
      description               = optional(string)
      virtual_network_subnet_id = optional(string)
      headers = optional(list(object({
        x_azure_fdid      = list(string)
        x_fd_health_probe = list(string)
        x_forwarded_for   = list(string)
        x_forwarded_host  = list(string)
      })))
    })))

    tags = optional(map(string))
  }))
  default = {}

  validation {
    condition     = alltrue([for k, v in coalesce(var.function_apps, {}) : contains(keys(coalesce(var.app_service_plans, {})), v.app_service_plan)])
    error_message = "Each function_apps entry's app_service_plan must be a key of var.app_service_plans."
  }
  validation {
    condition     = alltrue([for k, v in coalesce(var.function_apps, {}) : (v.storage_account_key != null) != (v.storage_account_id != null)])
    error_message = "function_apps: set exactly one of storage_account_key / storage_account_id."
  }
  validation {
    condition     = alltrue([for k, v in coalesce(var.function_apps, {}) : !(v.subnet_key != null && v.subnet_id != null)])
    error_message = "function_apps: set at most one of subnet_key / subnet_id."
  }
  validation {
    condition     = alltrue([for k, v in coalesce(var.function_apps, {}) : !(v.application_insights_key != null && v.application_insights_id != null)])
    error_message = "function_apps: set at most one of application_insights_key / application_insights_id."
  }
  validation {
    condition     = alltrue([for k, v in coalesce(var.function_apps, {}) : !(v.zip_deploy != null && try(v.zip_deploy.file_path, null) != null && try(v.zip_deploy.url, null) != null)])
    error_message = "function_apps: zip_deploy takes file_path or url, not both."
  }
  validation {
    condition = alltrue(flatten([
      for k, v in coalesce(var.function_apps, {}) : [
        for rk, r in v.app_settings_from_key_vault : (r.key_vault_key != null) != (r.key_vault_id != null)
      ]
    ]))
    error_message = "function_apps: each app_settings_from_key_vault entry needs exactly one of key_vault_key / key_vault_id."
  }
  validation {
    condition = alltrue([
      for k, v in coalesce(var.function_apps, {}) :
      v.identity != null && contains(["SystemAssigned", "SystemAssigned, UserAssigned"], try(v.identity.type, ""))
      if length(v.app_settings_from_key_vault) > 0
    ])
    error_message = "function_apps: app_settings_from_key_vault needs identity.type \"SystemAssigned\" or \"SystemAssigned, UserAssigned\"."
  }
}

variable "app_service_certificates" {
  description = "App Service certificate orders (purchased certificates; billed on creation). The map key is the default name."
  type = map(object({
    dns_name            = string           # "CN=example.com" format
    product_type        = string           # Standard or WildCard
    auto_renew          = optional(bool)   # Provider default true
    key_size            = optional(number) # Provider default 2048
    validity_in_years   = optional(number) # 1 or 3, provider default 1. Ignored after creation
    name                = optional(string)
    resource_group_name = optional(string)
    tags                = optional(map(string))
  }))
  default = {}
}

variable "static_web_apps" {
  description = "Static web apps."
  type = map(object({
    name                               = optional(string) # Overrides the default name <project>-<key>-<env>
    location                           = optional(string)
    resource_group_name                = optional(string)
    configuration_file_changes_enabled = optional(bool)
    preview_environments_enabled       = optional(bool)
    public_network_access_enabled      = optional(bool)
    sku                                = string # Free or Standard
    custom_domains = optional(list(object({
      domain_name     = string # Actual domain
      validation_type = string # cname-delegation or dns-txt-token
    })))
    identity = optional(object({
      type                      = string
      user_assigned_identity_id = optional(string)
      identity_ids              = optional(list(string))
    }))
    tags = optional(map(string))
  }))
  default = {}
}

variable "logic_apps" {
  description = "Logic App (Consumption) workflows. Triggers and actions can come from an exported workflow definition file and/or a recurrence trigger."
  type = map(object({
    name                = optional(string) # Overrides the default name <project>-<key>-logicapp
    resource_group_name = optional(string)
    location            = optional(string)
    enabled             = optional(bool, true)
    recurrence_trigger = optional(object({
      name             = string
      frequency        = string # Month, Week, Day, Hour, Minute or Second
      interval         = number
      start_time       = optional(string)       # RFC3339, e.g. 2000-01-02T03:04:05Z
      time_zone        = optional(string)       # Windows time zone name
      on_these_days    = optional(list(string)) # e.g. Monday
      at_these_hours   = optional(list(number)) # 0-23
      at_these_minutes = optional(list(number)) # 0-59
    }))
    # Path (relative to the working directory) to a JSON export of the workflow
    # ({"properties": {"definition": {"triggers": ..., "actions": ...}}}); each trigger and action becomes a resource
    file = optional(string)
    # Existing API connections the workflow binds to. The map key is the API connection resource
    # name, which may differ from the managed API type (e.g. a second connection "office365-2" to
    # the "office365" API). Both default to the map key.
    api_connections = optional(map(object({
      managed_api               = optional(string) # Managed API type
      connection_name           = optional(string) # API connection resource name
      connection_resource_group = optional(string) # Resource group of the connection; defaults to the workflow's
      connection_properties = optional(object({
        authentication = optional(object({
          type = string # e.g. "ManagedServiceIdentity"
        }))
      }))
    })))
    identity = optional(object({
      type         = string
      identity_ids = optional(list(string), [])
    }))
    tags = optional(map(string))
  }))
  default = {}
}

# ======================================================================
# Front Door
# ======================================================================

variable "front_doors" {
  description = <<-EOT
    Azure Front Door (Standard/Premium) profiles, keyed by a caller-chosen key. Each profile holds its endpoints,
    origin groups (with origins), routes, rule sets, custom domains, certificate secrets and security policies
    (WAF associations). Sub-resources reference each other by their keys within the same profile.
    Front Door is a global service, so there is no `location`.
  EOT
  type = map(object({
    name                     = optional(string)
    resource_group_name      = optional(string)
    sku_name                 = optional(string, "Premium_AzureFrontDoor") # Standard_AzureFrontDoor or Premium_AzureFrontDoor
    response_timeout_seconds = optional(number, 120)                      # 16 - 240
    identity = optional(object({
      type         = optional(string, "SystemAssigned") # SystemAssigned, UserAssigned, "SystemAssigned, UserAssigned" or None
      identity_ids = optional(list(string))
    }), {})
    log_scrubbing_match_variables = optional(list(string), []) # QueryStringArgNames, RequestIPAddress, RequestUri
    tags                          = optional(map(string))

    # Key vaults the profile's managed identity may read certificates from ("Key Vault Secrets User").
    # Needed when `secrets` point at certificates in these vaults.
    key_vault_access = optional(map(object({
      key_vault_key = optional(string) # Key of var.key_vaults
      key_vault_id  = optional(string) # Existing key vault
    })), {})

    endpoints = optional(map(object({
      name    = optional(string) # Globally unique host name prefix (<name>-<hash>.azurefd.net)
      enabled = optional(bool, true)
      tags    = optional(map(string))
    })), {})

    # Customer certificates (BYOC) for custom domains.
    secrets = optional(map(object({
      name = optional(string)
      # Either pass the certificate URI verbatim, e.g. https://<vault>.vault.azure.net/certificates/<name>
      # (App Service Certificate secrets are referenced this way) ...
      key_vault_certificate_id = optional(string)
      # ... or look a key vault certificate up by name.
      certificate_name = optional(string)
      key_vault_key    = optional(string)           # Key of var.key_vaults
      key_vault_id     = optional(string)           # Existing key vault
      version          = optional(string, "latest") # "latest" uses the versionless ID (auto-rotates); anything else pins the current version
    })), {})

    custom_domains = optional(map(object({
      name        = optional(string)
      host_name   = optional(string) # Defaults to the map key
      dns_zone_id = optional(string) # Azure DNS zone for automatic validation
      # Customer certificate: one of these; otherwise a Front Door managed certificate is used
      secret_key              = optional(string) # Key of this profile's `secrets`
      cdn_frontdoor_secret_id = optional(string) # Existing Front Door secret
      cipher_suite            = optional(string, "TLS12_2023")
    })), {})

    origin_groups = optional(map(object({
      name                                                      = optional(string)
      session_affinity_enabled                                  = optional(bool, false)
      restore_traffic_time_to_healed_or_new_endpoint_in_minutes = optional(number)
      load_balancing = optional(object({
        additional_latency_in_milliseconds = optional(number, 50)
        sample_size                        = optional(number, 4)
        successful_samples_required        = optional(number, 3)
      }), {})
      health_probe = optional(object({
        protocol            = optional(string, "Https") # Http or Https
        interval_in_seconds = optional(number, 100)     # 1 - 255
        request_type        = optional(string, "HEAD")  # GET or HEAD
        path                = optional(string, "/")
      }))
      origins = optional(map(object({
        name = optional(string)
        # One of: an existing host name, or the key of a web app created by this module (var.web_apps)
        host_name                      = optional(string)
        web_app_key                    = optional(string)
        origin_host_header             = optional(string) # Defaults to the web app host name for web_app_key origins
        enabled                        = optional(bool, true)
        certificate_name_check_enabled = optional(bool, true)
        priority                       = optional(number, 1)    # 1 - 5
        weight                         = optional(number, 1000) # 1 - 1000
        http_port                      = optional(number, 80)
        https_port                     = optional(number, 443)
        private_link = optional(object({ # Premium only
          target_id       = string
          location        = optional(string) # Defaults to the resource group location
          request_message = optional(string) # Defaults to "Request access for <host name>"
          target_type     = optional(string) # blob, blob_secondary, sites, web, ... (null for Load Balancer / Private Link Service)
        }))
      })), {})
    })), {})

    rule_sets = optional(map(object({
      name = optional(string) # Letters and digits only; defaults to the key with other characters removed
      rules = optional(map(object({
        name               = optional(string)
        order              = number
        behaviour_on_match = optional(string, "Continue") # Continue or Stop
        conditions = optional(list(object({
          type       = string # e.g. host_name, request_path, request_header, request_scheme, remote_address, ...
          operator   = string
          values     = optional(list(string))
          transforms = optional(list(string))
          name       = optional(string) # Header / cookie / post argument name
        })), [])
        actions = object({
          modify_request_header = optional(list(object({
            operator     = string # Append, Overwrite or Delete
            header_name  = string
            header_value = optional(string)
          })), [])
          modify_response_header = optional(list(object({
            operator     = string
            header_name  = string
            header_value = optional(string)
          })), [])
          url_redirect = optional(object({
            redirect_type         = string # Moved, Found, TemporaryRedirect or PermanentRedirect
            redirect_protocol     = optional(string)
            destination_host_name = optional(string)
            destination_path      = optional(string)
            destination_fragment  = optional(string)
            query_string          = optional(string)
          }))
          url_rewrite = optional(object({
            source_pattern                  = string
            destination_path                = string
            preserve_unmatched_path_enabled = optional(bool)
          }))
          route_configuration_override = optional(object({
            origin_group_key    = optional(string) # Key of this profile's `origin_groups`
            origin_group_id     = optional(string)
            forwarding_protocol = optional(string, "HttpsOnly")
            caching = object({
              behaviour               = string # HonorOrigin, OverrideAlways, OverrideIfOriginMissing or Disabled
              compression_enabled     = optional(bool)
              duration                = optional(string)
              query_string_behaviour  = optional(string)
              query_string_parameters = optional(list(string))
            })
          }))
        })
      })), {})
    })), {})

    # Built-in rule set attached to every route of the profile: common security response headers
    # (X-Content-Type-Options, Referrer-Policy, X-XSS-Protection, Permissions-Policy,
    # X-Permitted-Cross-Domain-Policies), HSTS on HTTPS and removal of Server / X-Powered-By.
    security_headers = optional(object({
      enabled                   = optional(bool, true)
      name                      = optional(string, "SecurityHeaders")
      referrer_policy           = optional(string, "strict-origin-when-cross-origin")
      permissions_policy        = optional(string, "accelerometer=(),autoplay=(),camera=(self),display-capture=(),encrypted-media=(),fullscreen=(),geolocation=(),gyroscope=(),magnetometer=(),microphone=(),midi=(),payment=(),picture-in-picture=(),publickey-credentials-get=(),screen-wake-lock=(),sync-xhr=(self),usb=(),web-share=(),xr-spatial-tracking=()")
      strict_transport_security = optional(string, "max-age=63072000;")
      remove_headers            = optional(list(string), ["Server", "X-Powered-By"])
    }), {})

    routes = optional(map(object({
      name                   = optional(string)
      endpoint_key           = string                 # Key of this profile's `endpoints`
      origin_group_key       = string                 # Key of this profile's `origin_groups`
      origin_keys            = optional(list(string)) # Defaults to every origin of the origin group
      custom_domain_keys     = optional(list(string), [])
      rule_set_keys          = optional(list(string), [])
      rule_set_ids           = optional(list(string), [])
      enabled                = optional(bool, true)
      patterns_to_match      = optional(list(string), ["/*"])
      supported_protocols    = optional(list(string), ["Http", "Https"])
      forwarding_protocol    = optional(string, "HttpsOnly") # HttpOnly, HttpsOnly or MatchRequest
      https_redirect_enabled = optional(bool, true)
      # Defaults to true when the route has no custom domains, false otherwise
      link_to_default_domain = optional(bool)
      origin_path            = optional(string)
      cache = optional(object({
        query_string_caching_behavior = optional(string, "IgnoreQueryString")
        query_strings                 = optional(list(string), [])
        compression_enabled           = optional(bool, true)
        content_types_to_compress     = optional(list(string), [])
      }))
    })), {})

    # WAF associations. A security policy needs at least one domain (custom domain or endpoint).
    security_policies = optional(map(object({
      name               = optional(string)
      waf_policy_key     = optional(string) # Key of var.front_door_waf_policies
      waf_policy_id      = optional(string) # Existing Front Door firewall policy
      custom_domain_keys = optional(list(string), [])
      endpoint_keys      = optional(list(string), [])
      patterns_to_match  = optional(list(string), ["/*"])
    })), {})

    diagnostic_settings = optional(map(object({
      name                           = optional(string)
      log_analytics_workspace_key    = optional(string) # Key of var.log_analytics_workspaces
      log_analytics_workspace_id     = optional(string)
      storage_account_id             = optional(string)
      eventhub_namespace             = optional(string)
      eventhub_authorization_rule_id = optional(string)
      log_categories = object({
        FrontDoorAccessLog                 = optional(bool)
        FrontDoorHealthProbeLog            = optional(bool)
        FrontDoorWebApplicationFirewallLog = optional(bool)
        AllMetrics                         = optional(bool)
      })
    })), {})
  }))
  default = {}

  validation {
    condition = alltrue(flatten([
      for fd in values(coalesce(var.front_doors, {})) : [
        for og in values(fd.origin_groups) : [
          for o in values(og.origins) : (o.host_name == null) != (o.web_app_key == null)
        ]
      ]
    ]))
    error_message = "Each front_doors[*].origin_groups[*].origins entry must set exactly one of `host_name` or `web_app_key`."
  }

  validation {
    condition = alltrue(flatten([
      for fd in values(coalesce(var.front_doors, {})) : [
        for s in values(fd.secrets) : s.key_vault_certificate_id != null ? s.certificate_name == null : (
          s.certificate_name != null && ((s.key_vault_key == null) != (s.key_vault_id == null))
        )
      ]
    ]))
    error_message = "Each front_doors[*].secrets entry must set either `key_vault_certificate_id`, or `certificate_name` with exactly one of `key_vault_key` / `key_vault_id`."
  }

  validation {
    condition = alltrue(flatten([
      for fd in values(coalesce(var.front_doors, {})) : [
        for kv in values(fd.key_vault_access) : (kv.key_vault_key == null) != (kv.key_vault_id == null)
      ]
    ]))
    error_message = "Each front_doors[*].key_vault_access entry must set exactly one of `key_vault_key` or `key_vault_id`."
  }

  validation {
    condition = alltrue(flatten([
      for fd in values(coalesce(var.front_doors, {})) : [
        for d in values(fd.custom_domains) : (d.secret_key == null || d.cdn_frontdoor_secret_id == null) && (d.secret_key == null || contains(keys(fd.secrets), d.secret_key))
      ]
    ]))
    error_message = "front_doors[*].custom_domains: set at most one of `secret_key` / `cdn_frontdoor_secret_id`, and `secret_key` must be a key of the profile's `secrets`."
  }

  validation {
    condition = alltrue(flatten([
      for fd in values(coalesce(var.front_doors, {})) : [
        for r in values(fd.routes) : concat(
          [contains(keys(fd.endpoints), r.endpoint_key), contains(keys(fd.origin_groups), r.origin_group_key)],
          [for k in r.custom_domain_keys : contains(keys(fd.custom_domains), k)],
          [for k in r.rule_set_keys : contains(keys(fd.rule_sets), k)],
          [for k in coalesce(r.origin_keys, []) : contains(keys(try(fd.origin_groups[r.origin_group_key].origins, {})), k)],
        )
      ]
    ]))
    error_message = "front_doors[*].routes: endpoint_key, origin_group_key, origin_keys, custom_domain_keys and rule_set_keys must reference keys of the same profile."
  }

  validation {
    condition = alltrue(flatten([
      for fd in values(coalesce(var.front_doors, {})) : [
        for p in values(fd.security_policies) : concat(
          [(p.waf_policy_key == null) != (p.waf_policy_id == null), length(p.custom_domain_keys) + length(p.endpoint_keys) > 0],
          [for k in p.custom_domain_keys : contains(keys(fd.custom_domains), k)],
          [for k in p.endpoint_keys : contains(keys(fd.endpoints), k)],
        )
      ]
    ]))
    error_message = "front_doors[*].security_policies: set exactly one of `waf_policy_key` / `waf_policy_id`, and at least one of `custom_domain_keys` / `endpoint_keys` referencing keys of the same profile."
  }

  validation {
    condition = alltrue(flatten([
      for fd in values(coalesce(var.front_doors, {})) : [
        for rs in values(fd.rule_sets) : [
          for r in values(rs.rules) : [
            for c in r.conditions : contains([
              "client_port", "device_type", "host_name", "http_version", "post_argument", "query_string", "remote_address",
              "request_body", "request_cookies", "request_file_extension", "request_filename", "request_header",
              "request_method", "request_path", "request_scheme", "request_url", "server_port", "socket_address", "ssl_protocol",
            ], c.type)
          ]
        ]
      ]
    ]))
    error_message = "front_doors[*].rule_sets[*].rules[*].conditions[*].type must be one of the azurerm_cdn_frontdoor_rule condition blocks (host_name, request_path, request_header, ...)."
  }
}

variable "front_door_waf_policies" {
  description = "Front Door WAF (firewall) policies, keyed by a caller-chosen key. Attach them to a profile through front_doors[*].security_policies[*].waf_policy_key."
  type = map(object({
    name                                      = optional(string) # Letters and digits only
    resource_group_name                       = optional(string)
    sku_name                                  = optional(string, "Premium_AzureFrontDoor") # Must match the profile SKU; managed rules need Premium
    mode                                      = string                                     # Detection or Prevention
    enabled                                   = optional(bool, true)
    redirect_url                              = optional(string)
    custom_block_response_status_code         = optional(number, 403)
    custom_block_response_body                = optional(string) # Base64 HTML (max 32 KB). Defaults to a minimal page showing the {{azure-ref}} tracking ID
    js_challenge_cookie_expiration_in_minutes = optional(number)
    captcha_cookie_expiration_in_minutes      = optional(number)
    request_body_check_enabled                = optional(bool, true)
    include_common_rules                      = optional(bool, true) # Apply the front_door_waf_common_* inputs to this policy
    tags                                      = optional(map(string))

    log_scrubbing = optional(object({
      enabled = optional(bool, true)
      rules = list(object({
        enabled        = optional(bool, true)
        match_variable = string                        # QueryStringArgNames, RequestBodyJsonArgNames, RequestBodyPostArgNames, RequestCookieNames, RequestHeaderNames, RequestIPAddress, RequestUri
        operator       = optional(string, "EqualsAny") # Equals or EqualsAny
        selector       = optional(string)
      }))
    }))

    custom_rules = optional(map(object({
      name                           = optional(string) # Letters and digits only; defaults to the key with other characters removed
      priority                       = number
      type                           = string # MatchRule or RateLimitRule
      enabled                        = optional(bool, true)
      action                         = optional(string, "Block") # Allow, Block, Log, Redirect or JSChallenge
      rate_limit_duration_in_minutes = optional(number)
      rate_limit_threshold           = optional(number)
      match_conditions = list(object({
        match_variable   = string
        operator         = string # Any, BeginsWith, Contains, EndsWith, Equal, GeoMatch, GreaterThan, GreaterThanOrEqual, IPMatch, LessThan, LessThanOrEqual, RegEx
        selector         = optional(string)
        match_values     = list(string)
        transforms       = optional(list(string), [])
        negate_condition = optional(bool, false)
      }))
    })), {})

    # Managed rule sets keyed by a caller-chosen key. Overrides are keyed by rule group name, their rules by rule ID.
    managed_rule_sets = optional(map(object({
      type    = string # Microsoft_DefaultRuleSet, Microsoft_BotManagerRuleSet, ...
      version = string
      action  = optional(string, "Block")
      exclusions = optional(list(object({
        match_variable = string
        operator       = string
        selector       = string
      })), [])
      overrides = optional(map(object({
        exclusions = optional(list(object({
          match_variable = string
          operator       = string
          selector       = string
        })), [])
        rules = optional(map(object({
          enabled = optional(bool, true)
          action  = optional(string, "AnomalyScoring")
          exclusions = optional(list(object({
            match_variable = string
            operator       = string
            selector       = string
          })), [])
        })), {})
      })), {})
      })), {
      default_rule_set = { type = "Microsoft_DefaultRuleSet", version = "2.2" }
      bot_manager      = { type = "Microsoft_BotManagerRuleSet", version = "1.1" }
    })
  }))
  default = {}
}

variable "front_door_waf_common_custom_rules" {
  description = "Custom rules added to every Front Door WAF policy (unless the policy sets include_common_rules = false). A policy's own custom rule with the same key replaces the common one."
  type = map(object({
    name                           = optional(string)
    priority                       = number
    type                           = string
    enabled                        = optional(bool, true)
    action                         = optional(string, "Block")
    rate_limit_duration_in_minutes = optional(number)
    rate_limit_threshold           = optional(number)
    match_conditions = list(object({
      match_variable   = string
      operator         = string
      selector         = optional(string)
      match_values     = list(string)
      transforms       = optional(list(string), [])
      negate_condition = optional(bool, false)
    }))
  }))
  default = {}
}

variable "front_door_waf_common_exclusions" {
  description = "Rule-set-wide exclusions added to the matching managed rule set of every Front Door WAF policy (unless the policy sets include_common_rules = false)."
  type = map(object({
    rule_set_type  = optional(string, "Microsoft_DefaultRuleSet")
    match_variable = string
    operator       = string
    selector       = string
  }))
  default = {}
}

variable "front_door_waf_common_rule_group_overrides" {
  description = <<-EOT
    Rule group overrides (group exclusions and per-rule settings) merged into the matching managed rule set of every
    Front Door WAF policy (unless the policy sets include_common_rules = false). Keyed by rule group name (or set
    `rule_group_name`). Exclusions are combined with the policy's own; for the same rule ID the policy's rule wins.
  EOT
  type = map(object({
    rule_group_name = optional(string) # Defaults to the map key
    rule_set_type   = optional(string, "Microsoft_DefaultRuleSet")
    exclusions = optional(list(object({
      match_variable = string
      operator       = string
      selector       = string
    })), [])
    rules = optional(map(object({
      enabled = optional(bool, true)
      action  = optional(string, "AnomalyScoring")
      exclusions = optional(list(object({
        match_variable = string
        operator       = string
        selector       = string
      })), [])
    })), {})
  }))
  default = {}
}

# ======================================================================
# Monitoring (alerts, Application Insights, Grafana)
# ======================================================================

variable "application_insights" {
  description = "Workspace-based Application Insights components. Other resources reference one with `application_insights_key`."
  type = map(object({
    name                = optional(string) # Overrides default naming
    resource_group_name = optional(string)
    location            = optional(string)
    application_type    = optional(string, "web") # web, java, Node.JS, MobileCenter, ios, other, phone, store

    # Log Analytics workspace that stores the telemetry. Set exactly one.
    log_analytics_workspace_key = optional(string) # Key of var.log_analytics_workspaces
    log_analytics_workspace_id  = optional(string) # ID of an existing workspace

    daily_data_cap_in_gb                 = optional(number) # Defaults to 100
    daily_data_cap_notifications_enabled = optional(bool)
    retention_in_days                    = optional(number) # Defaults to 90
    sampling_percentage                  = optional(number) # Defaults to 100
    ip_masking_enabled                   = optional(bool)   # Defaults to true
    local_authentication_enabled         = optional(bool)   # Defaults to true
    internet_ingestion_enabled           = optional(bool)   # Defaults to true
    internet_query_enabled               = optional(bool)   # Defaults to true
    tags                                 = optional(map(string))
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in coalesce(var.application_insights, {}) :
      (v.log_analytics_workspace_key != null) != (v.log_analytics_workspace_id != null)
    ])
    error_message = "Each application_insights entry must set exactly one of log_analytics_workspace_key or log_analytics_workspace_id."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.application_insights, {}) :
      v.log_analytics_workspace_key == null || contains(keys(coalesce(var.log_analytics_workspaces, {})), coalesce(v.log_analytics_workspace_key, "-"))
    ])
    error_message = "application_insights.*.log_analytics_workspace_key must be a key of var.log_analytics_workspaces."
  }
}

variable "action_groups" {
  description = "Monitor action groups. Alerts reference one with `action_group_keys`."
  type = map(object({
    name                = optional(string) # Overrides default naming
    short_name          = optional(string) # Max 12 characters; overrides default naming
    resource_group_name = optional(string)
    location            = optional(string, "global")
    enabled             = optional(bool, true)
    email_recipients = optional(list(object({
      name                    = string
      email_address           = string
      use_common_alert_schema = optional(bool, false)
    })), [])
    sms_recipients = optional(list(object({
      name         = string
      country_code = string # e.g. "1" for the United States
      phone_number = string
    })), [])
    webhook_receivers = optional(list(object({
      name                    = string
      service_uri             = string
      use_common_alert_schema = optional(bool, false)
    })), [])
    # Notifies every member of an Azure RBAC role on the subscription (e.g. Owner)
    arm_role_receivers = optional(list(object({
      name                    = string
      role_id                 = string # Role definition GUID
      use_common_alert_schema = optional(bool, false)
    })), [])
    tags = optional(map(string))
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in coalesce(var.action_groups, {}) : v.short_name == null || length(coalesce(v.short_name, "-")) <= 12
    ])
    error_message = "action_groups.*.short_name must be at most 12 characters."
  }
}

variable "predefined_alerts" {
  description = <<-EOT
    Subscription-wide alerts whose definitions live in this module. Each entry picks an alert
    `type` (defaults to the map key) and where to send it. All types are scoped to the whole
    subscription: enable them from one deployment per subscription, or notifications arrive twice.
    Types: service_health, resource_health, role_assignment_changed, resource_deleted.
  EOT
  type = map(object({
    type                = optional(string) # Defaults to the map key
    name                = optional(string) # Overrides default naming
    resource_group_name = optional(string)
    location            = optional(string) # resource_deleted only; activity log alerts are always "global"
    enabled             = optional(bool, true)

    # Where to send it. At least one of these must be non-empty, and both can be set.
    action_group_keys = optional(list(string), []) # Keys of var.action_groups
    action_group_ids  = optional(list(string), []) # IDs of existing action groups

    # service_health only. Region display names, e.g. ["West Europe", "Global"]. null = all regions.
    service_health_regions = optional(list(string))

    # resource_deleted only. Workspace that receives the subscription activity log
    # (AzureActivity table). Set exactly one. Exporting the activity log there
    # (a subscription diagnostic setting) is NOT done by this module.
    log_analytics_workspace_key = optional(string) # Key of var.log_analytics_workspaces
    log_analytics_workspace_id  = optional(string) # ID of an existing workspace
    # Callers to ignore, as they appear in AzureActivity.Caller (a UPN for users, an
    # object ID for service principals), e.g. the identity that runs Terraform.
    excluded_callers = optional(list(string), [])
    severity         = optional(number, 3) # 0 critical .. 4 verbose
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in coalesce(var.predefined_alerts, {}) :
      contains(["service_health", "resource_health", "role_assignment_changed", "resource_deleted"], coalesce(v.type, k))
    ])
    error_message = "predefined_alerts.*.type (or the key, when type is not set) must be one of: service_health, resource_health, role_assignment_changed, resource_deleted."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.predefined_alerts, {}) :
      length(v.action_group_keys) + length(v.action_group_ids) > 0
    ])
    error_message = "Each predefined_alerts entry needs at least one action group, in action_group_keys or action_group_ids."
  }

  validation {
    condition = alltrue(flatten([
      for k, v in coalesce(var.predefined_alerts, {}) : [
        for g in v.action_group_keys : contains(keys(coalesce(var.action_groups, {})), g)
      ]
    ]))
    error_message = "predefined_alerts.*.action_group_keys must reference keys of var.action_groups. Use action_group_ids for existing action groups."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.predefined_alerts, {}) :
      coalesce(v.type, k) != "resource_deleted" || ((v.log_analytics_workspace_key != null) != (v.log_analytics_workspace_id != null))
    ])
    error_message = "A resource_deleted predefined alert must set exactly one of log_analytics_workspace_key or log_analytics_workspace_id."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.predefined_alerts, {}) :
      v.log_analytics_workspace_key == null || contains(keys(coalesce(var.log_analytics_workspaces, {})), coalesce(v.log_analytics_workspace_key, "-"))
    ])
    error_message = "predefined_alerts.*.log_analytics_workspace_key must be a key of var.log_analytics_workspaces."
  }
}

variable "azure_monitor_workspaces" {
  description = "Azure Monitor workspaces (managed Prometheus). Grafana links one with `azure_monitor_workspace_keys`."
  type = map(object({
    name                          = optional(string) # Overrides default naming
    resource_group_name           = optional(string)
    location                      = optional(string)
    public_network_access_enabled = optional(bool) # Defaults to true
    tags                          = optional(map(string))
  }))
  default = {}
}

variable "managed_grafana" {
  description = "Azure Managed Grafana workspaces."
  type = map(object({
    name                                   = optional(string) # Overrides default naming (2-23 characters)
    resource_group_name                    = optional(string)
    location                               = optional(string)
    grafana_major_version                  = optional(string, "12") # "12" or "13"
    sku                                    = optional(string)       # Standard (default) or Essential
    api_key_enabled                        = optional(bool)
    deterministic_outbound_ip_enabled      = optional(bool)
    public_network_access_enabled          = optional(bool, true)
    zone_redundancy_enabled                = optional(bool)
    auto_generated_domain_name_label_scope = optional(string)

    # Azure Monitor workspaces Grafana can query
    azure_monitor_workspace_keys = optional(list(string), []) # Keys of var.azure_monitor_workspaces
    azure_monitor_workspace_ids  = optional(list(string), []) # IDs of existing Azure Monitor workspaces

    identity = optional(object({
      type         = optional(string, "SystemAssigned") # "SystemAssigned", "UserAssigned" or "SystemAssigned, UserAssigned"
      identity_ids = optional(list(string))             # Required when UserAssigned is included
    }), {})

    # Grants the system-assigned identity "Monitoring Reader" and "Monitoring Data Reader"
    # on the current subscription, so Grafana can read Azure Monitor metrics, logs and
    # managed Prometheus data. Needs a system-assigned identity.
    subscription_monitoring_reader_enabled = optional(bool, true)

    smtp = optional(object({
      enabled                   = optional(bool, true)
      from_address              = string
      from_name                 = optional(string)
      host                      = string                                    # hostname:port
      start_tls_policy          = optional(string, "OpportunisticStartTLS") # OpportunisticStartTLS, NoStartTLS, MandatoryStartTLS
      user                      = string
      verification_skip_enabled = optional(bool, false)
      # Key vault secret holding the SMTP password. Set exactly one of key_vault_key or key_vault_id.
      password = object({
        key_vault_key = optional(string) # Key of var.key_vaults
        key_vault_id  = optional(string) # ID of an existing key vault
        secret_name   = string
      })
    }))

    # Role assignments on the Grafana workspace, e.g. "Grafana Admin", "Grafana Editor",
    # "Grafana Viewer". Keys are object IDs, or names: UPN for users, display name for
    # groups and service principals
    iam = optional(object({
      users              = optional(map(list(string)))
      groups             = optional(map(list(string)))
      service_principals = optional(map(list(string)))
    }))

    diagnostic_settings = optional(map(object({
      name                           = optional(string)
      log_analytics_workspace_key    = optional(string)
      log_analytics_workspace_id     = optional(string)
      storage_account_id             = optional(string)
      eventhub_namespace             = optional(string) # passed to eventhub_name
      eventhub_authorization_rule_id = optional(string)
      log_categories = object({
        Audit      = optional(bool) # "audit" category group (Grafana login events); creates a separate diagnostic setting
        AllMetrics = optional(bool)
      })
    })))

    tags = optional(map(string))
  }))
  default = {}

  validation {
    condition = alltrue(flatten([
      for k, v in coalesce(var.managed_grafana, {}) : [
        for w in v.azure_monitor_workspace_keys : contains(keys(coalesce(var.azure_monitor_workspaces, {})), w)
      ]
    ]))
    error_message = "managed_grafana.*.azure_monitor_workspace_keys must reference keys of var.azure_monitor_workspaces."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.managed_grafana, {}) :
      v.smtp == null || ((try(v.smtp.password.key_vault_key, null) != null) != (try(v.smtp.password.key_vault_id, null) != null))
    ])
    error_message = "managed_grafana.*.smtp.password must set exactly one of key_vault_key or key_vault_id."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.managed_grafana, {}) :
      !v.subscription_monitoring_reader_enabled || strcontains(v.identity.type, "SystemAssigned")
    ])
    error_message = "managed_grafana.*.subscription_monitoring_reader_enabled needs a SystemAssigned identity; set it to false or include SystemAssigned in identity.type."
  }
}

# ======================================================================
# Identity, registries, storage and communication
# ======================================================================

variable "storage_accounts" {
  description = "Create storage accounts with optional containers, file shares, queues, tables, private endpoints and role assignments"
  type = map(
    object(
      {
        name                             = optional(string)             # Overrides default naming
        resource_group_name              = optional(string)             # Deploys in different than the module's resource group
        location                         = optional(string)             # Overrides default location from var.location
        account_tier                     = optional(string, "Standard") # Standard and Premium. For BlockBlobStorage and FileStorage accounts only Premium is valid
        account_kind                     = optional(string)             # BlobStorage, BlockBlobStorage, FileStorage, Storage and StorageV2. Defaults to StorageV2
        account_replication_type         = optional(string, "LRS")      # LRS, GRS, RAGRS, ZRS, GZRS and RAGZRS
        access_tier                      = optional(string)             # Hot, Cool, Cold or Premium (BlobStorage, FileStorage and StorageV2 only). Defaults to Hot
        allow_nested_items_to_be_public  = optional(bool)
        cross_tenant_replication_enabled = optional(bool)
        shared_access_key_enabled        = optional(bool) # Provider default is true. Set false to force Entra ID (OAuth) access only
        containers = optional(map(object({
          access_type = string # private, blob or container
          metadata    = optional(map(string))
        })))
        file_shares = optional(map(object({
          metadata = optional(map(string))
          quota    = optional(number, 5) # GiB
        })))
        tables = optional(map(object({
          metadata = optional(map(string)) # Accepted for compatibility; tables have no metadata
        })))
        queues = optional(map(object({
          metadata = optional(map(string))
        })))
        # One private endpoint (kept for compatibility); use private_endpoints for several
        private_endpoint = optional(object({
          endpoint_type                 = optional(string) # Sub-resource: blob, file, queue, table, web, dfs. Required here
          name                          = optional(string)
          resource_group_name           = optional(string)
          location                      = optional(string) # Must match the subnet's region. Defaults to the storage account's location
          subnet_key                    = optional(string) # "<vnet_key>/<subnet_key>" from var.vnets
          subnet_id                     = optional(string) # Existing subnet ID
          private_dns_zone_key          = optional(string) # Key of var.private_dns_zones
          private_dns_zone_id           = optional(string) # Existing private DNS zone ID
          private_dns_zone_ids          = optional(list(string))
          custom_network_interface_name = optional(string)
          tags                          = optional(map(string))
        }))
        # Several private endpoints, keyed by caller; endpoint_type defaults to the map key (e.g. blob, file)
        private_endpoints = optional(map(object({
          endpoint_type                 = optional(string)
          name                          = optional(string)
          resource_group_name           = optional(string)
          location                      = optional(string)
          subnet_key                    = optional(string)
          subnet_id                     = optional(string)
          private_dns_zone_key          = optional(string)
          private_dns_zone_id           = optional(string)
          private_dns_zone_ids          = optional(list(string))
          custom_network_interface_name = optional(string)
          tags                          = optional(map(string))
        })))
        # Role assignments on the storage account. Keys are object IDs or names (UPN / display name), values are role names
        iam = optional(object({
          users              = optional(map(list(string)))
          groups             = optional(map(list(string)))
          service_principals = optional(map(list(string)))
        }))
        tags = optional(map(string))
      }
  ))
  default = {}

  validation {
    condition = alltrue([
      for k, v in coalesce(var.storage_accounts, {}) :
      v.private_endpoint == null || try(v.private_endpoint.endpoint_type != null, false)
    ])
    error_message = "storage_accounts[*].private_endpoint.endpoint_type is required."
  }

  validation {
    condition = alltrue(flatten([
      for k, v in coalesce(var.storage_accounts, {}) : [
        for pe in concat(v.private_endpoint != null ? [v.private_endpoint] : [], values(coalesce(v.private_endpoints, {}))) :
        (pe.subnet_key != null) != (pe.subnet_id != null)
      ]
    ]))
    error_message = "Each storage account private endpoint needs exactly one of subnet_key or subnet_id."
  }
}

variable "container_registries" {
  description = "Create Azure Container Registries, optionally with customer-managed key encryption, GitHub Actions OIDC push identities, role assignments and diagnostic settings"
  type = map(object({
    name                          = optional(string) # Overrides default naming (5-50 alphanumeric characters, globally unique)
    resource_group_name           = optional(string)
    location                      = optional(string)
    sku                           = optional(string, "Standard") # Basic, Standard or Premium
    admin_enabled                 = optional(bool, false)
    public_network_access_enabled = optional(bool, true)
    network_rule_bypass_option    = optional(string, "None") # "AzureServices" or "None"
    quarantine_policy_enabled     = optional(bool, false)
    retention_policy_in_days      = optional(number) # Untagged manifest retention (Premium only). Defaults to 7 on Premium
    zone_redundancy_enabled       = optional(bool, false)
    georeplications = optional(list(object({ # Premium only
      location                        = string
      zone_redundancy_enabled         = optional(bool, false)
      global_endpoint_routing_enabled = optional(bool, false)
      tags                            = optional(map(string))
    })))

    # Managed identity of the registry. A user-assigned identity for encryption is added automatically
    identity = optional(object({
      type         = optional(string, "SystemAssigned") # SystemAssigned, UserAssigned or "SystemAssigned, UserAssigned"
      identity_ids = optional(list(string), [])
    }))

    # Customer-managed key encryption (Premium only). The module creates a user-assigned identity for it and,
    # unless key_vault_key_id is given, an RSA key in the selected vault. The vault needs soft delete and purge protection.
    encryption = optional(object({
      key_vault_key_id = optional(string) # Existing key (versionless key ID). Grant the identity access yourself unless a vault is also selected
      key_vault_key    = optional(string) # Key of var.key_vaults: the key is created there and the identity is granted access
      key_vault_id     = optional(string) # Existing key vault ID: the key is created there and the identity is granted access
      key_name         = optional(string) # Name of the created key. Defaults to "<registry name>-cmk"
      key_size         = optional(number, 2048)
    }))

    # GitHub Actions OIDC: one user-assigned identity per entry with a federated credential and the given roles on the registry
    github_oidc = optional(map(object({
      organization = string                   # GitHub organization or user owning the repository
      repository   = string                   # Repository name
      branch       = optional(string, "main") # Used unless environment or subject is set
      environment  = optional(string)         # GitHub environment; subject becomes repo:<org>/<repo>:environment:<env>
      subject      = optional(string)         # Full custom subject claim; overrides branch and environment
      name         = optional(string)         # Overrides the identity name
      roles        = optional(list(string), ["AcrPush"])
    })), {})

    # Role assignments on the registry. Keys are object IDs or names (UPN / display name), values are role names (e.g. AcrPull)
    iam = optional(object({
      users              = optional(map(list(string)))
      groups             = optional(map(list(string)))
      service_principals = optional(map(list(string)))
    }))

    diagnostic_settings = optional(map(object({
      name                           = optional(string)
      log_analytics_workspace_key    = optional(string) # Key of var.log_analytics_workspaces
      log_analytics_workspace_id     = optional(string)
      storage_account_id             = optional(string)
      eventhub_namespace             = optional(string)
      eventhub_authorization_rule_id = optional(string)
      log_categories = object({
        ContainerRegistryLoginEvents      = optional(bool)
        ContainerRegistryRepositoryEvents = optional(bool)
        Audit                             = optional(bool) # "audit" category group (login and repository events), written by a separate diagnostic setting. Do not combine with the two categories above
        AllMetrics                        = optional(bool)
      })
    })))

    tags = optional(map(string))
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in coalesce(var.container_registries, {}) :
      v.sku == "Premium" || (v.encryption == null && length(coalesce(v.georeplications, [])) == 0)
    ])
    error_message = "container_registries: encryption and georeplications require sku = \"Premium\"."
  }

  validation {
    condition = alltrue([
      for k, v in coalesce(var.container_registries, {}) :
      v.encryption == null || try(length(compact([v.encryption.key_vault_key_id, v.encryption.key_vault_key, v.encryption.key_vault_id])) >= 1 && !(v.encryption.key_vault_key != null && v.encryption.key_vault_id != null), false)
    ])
    error_message = "container_registries[*].encryption needs key_vault_key_id, or one of key_vault_key / key_vault_id (not both)."
  }
}

variable "app_registrations" {
  description = "Create Entra ID application registrations with their service principals and, optionally, rotating client secrets stored in a key vault"
  type = map(object({
    display_name = optional(string) # Defaults to the map key
    # Additional owners; the identity running Terraform is always an owner. Entries are object IDs or names (UPN / display name)
    owners = optional(object({
      users              = optional(list(string), [])
      service_principals = optional(list(string), [])
    }))
    description                  = optional(string)
    sign_in_audience             = optional(string) # AzureADMyOrg (provider default), AzureADMultipleOrgs, AzureADandPersonalMicrosoftAccount, PersonalMicrosoftAccount
    template_id                  = optional(string) # Gallery application template ID. ForceNew; set it only to match an application created from a gallery template
    enterprise_application       = optional(bool, false)
    custom_single_sign_on        = optional(bool, false)
    gallery_application          = optional(bool, false)
    hide                         = optional(bool, false) # Hide the enterprise application from users' app lists
    app_role_assignment_required = optional(bool)        # Require users and groups to be assigned to the enterprise application before they can sign in
    identifier_uris              = optional(list(string))
    group_membership_claims      = optional(list(string), []) # None, SecurityGroup, DirectoryRole, ApplicationGroup or All
    tags                         = optional(map(string))

    # Client secrets, one per name, rotated by Terraform. Stored in a key vault when key_vault_key or key_vault_id is set
    secrets              = optional(list(string), [])
    secret_rotation_days = optional(number, 165) # Must be lower than secret_expiry_days; the gap is the window to apply the rotation
    secret_expiry_days   = optional(number, 180)
    key_vault_key        = optional(string) # Key of var.key_vaults to store secrets in
    key_vault_id         = optional(string) # Existing key vault ID to store secrets in

    api = optional(object({
      known_client_applications      = optional(list(string), [])
      mapped_claims_enabled          = optional(bool, false)
      requested_access_token_version = optional(number, 2)
      # Keyed by scope value (e.g. "user_impersonation")
      oauth2_permission_scopes = optional(map(object({
        id                         = optional(string) # GUID. Generated when omitted
        admin_consent_description  = string
        admin_consent_display_name = optional(string) # Defaults to the scope value
        user_consent_description   = optional(string)
        user_consent_display_name  = optional(string)
        enabled                    = optional(bool, true)
        type                       = optional(string, "User") # "User" or "Admin"
      })), {})
    }))

    optional_claims = optional(object({
      id_token = optional(list(object({
        name                  = string
        essential             = optional(bool, false)
        additional_properties = optional(list(string), [])
        source                = optional(string)
      })), [])
      access_token = optional(list(object({
        name                  = string
        essential             = optional(bool, false)
        additional_properties = optional(list(string), [])
        source                = optional(string)
      })), [])
      saml2_token = optional(list(object({
        name                  = string
        essential             = optional(bool, false)
        additional_properties = optional(list(string), [])
        source                = optional(string)
      })), [])
    }))

    # Keyed by role value
    app_roles = optional(map(object({
      id                   = optional(string) # GUID. Generated when omitted
      allowed_member_types = list(string)     # "User" and/or "Application"
      description          = string
      display_name         = string
      enabled              = optional(bool, true)
    })), {})

    required_access = optional(list(object({
      resource_app_id = string # Application (client) ID of the API, e.g. 00000003-0000-0000-c000-000000000000 for Microsoft Graph
      resource_scopes = list(object({
        id   = string # Scope or app role ID
        type = string # "Scope" or "Role"
      }))
    })), [])

    web = optional(object({
      redirect_uris = optional(list(string), [])
      home_page_url = optional(string)
      logout_url    = optional(string)
      implicit_grant = optional(object({
        access_token_issuance_enabled = optional(bool, false)
        id_token_issuance_enabled     = optional(bool, false)
      }))
    }))
    single_page_application = optional(object({
      redirect_uris = list(string)
    }))
    public_client = optional(object({
      redirect_uris = list(string)
    }))
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in coalesce(var.app_registrations, {}) :
      !(v.key_vault_key != null && v.key_vault_id != null) && v.secret_rotation_days < v.secret_expiry_days
    ])
    error_message = "app_registrations: set at most one of key_vault_key / key_vault_id, and secret_rotation_days must be lower than secret_expiry_days."
  }
}

variable "communication_services" {
  description = "Create Azure Communication Services, optionally storing the primary connection string in a key vault"
  type = map(object({
    name                = optional(string)
    resource_group_name = optional(string)
    data_location       = optional(string, "Europe") # Africa, Asia Pacific, Australia, Brazil, Canada, Europe, France, Germany, India, Japan, Korea, Norway, Switzerland, UAE, UK, usgov, United States
    key_vault_key       = optional(string)           # Key of var.key_vaults to store the connection string in
    key_vault_id        = optional(string)           # Existing key vault ID to store the connection string in
    tags                = optional(map(string))
  }))
  default = {}

  validation {
    condition     = alltrue([for k, v in coalesce(var.communication_services, {}) : !(v.key_vault_key != null && v.key_vault_id != null)])
    error_message = "communication_services: set at most one of key_vault_key / key_vault_id."
  }
}

variable "email_communication_services" {
  description = "Create Email Communication Services with domains, sender usernames and links to communication services"
  type = map(object({
    name                = optional(string)
    resource_group_name = optional(string)
    data_location       = optional(string, "Europe")
    tags                = optional(map(string))
    domains = optional(map(object({
      name                             = optional(string) # Custom domain name, defaults to the map key. Ignored for AzureManaged
      domain_management                = string           # AzureManaged, CustomerManaged or CustomerManagedInExchangeOnline
      user_engagement_tracking_enabled = optional(bool, false)
      # Link the domain to a communication service (a key of var.communication_services, or an existing ID).
      # Customer-managed domains must be verified first: see the email_communication_service_domain_verification output
      communication_service_key = optional(string)
      communication_service_id  = optional(string)
      tags                      = optional(map(string))
      sender_usernames = optional(map(object({
        name         = optional(string) # Defaults to the map key
        display_name = optional(string)
      })), {})
    })), {})
  }))
  default = {}

  validation {
    condition = alltrue(flatten([
      for k, v in coalesce(var.email_communication_services, {}) : [
        for d in values(coalesce(v.domains, {})) : !(d.communication_service_key != null && d.communication_service_id != null)
      ]
    ]))
    error_message = "email_communication_services domains: set at most one of communication_service_key / communication_service_id."
  }
}
