locals {
  azure_firewalls = var.azure_firewalls != null ? var.azure_firewalls : {}

  azure_firewall_names = {
    for k, v in local.azure_firewalls :
    k => v.name != null ? v.name : lower("${var.project_name}-${k}-fw-${var.environment}")
  }

  # Firewalls that get a policy created by the module (no existing firewall_policy_id)
  azure_firewall_policies = { for k, v in local.azure_firewalls : k => v if v.firewall_policy_id == null }

  azure_firewalls_with_management_ip = { for k, v in local.azure_firewalls : k => v if v.management_ip_configuration != null }

  azure_firewall_dnat_rules = {
    for k, v in local.azure_firewall_policies : k => v
    if length(coalesce(try(v.rules.dnat_rule_collections, null), {})) > 0
  }

  azure_firewall_network_rules = {
    for k, v in local.azure_firewall_policies : k => v
    if length(coalesce(try(v.rules.network_rule_collections, null), {})) > 0
  }

  azure_firewall_application_rules = {
    for k, v in local.azure_firewall_policies : k => v
    if length(coalesce(try(v.rules.application_rule_collections, null), {})) > 0
  }

  azure_firewall_diagnostic_settings = merge([
    for fw_key, fw in local.azure_firewalls : {
      for diag_key, diag in coalesce(fw.diagnostic_settings, {}) :
      "${fw_key}/${diag_key}" => merge(diag, {
        firewall = fw_key
        diag_key = diag_key
      })
    }
  ]...)

  azure_firewall_public_ip_diagnostic_settings = merge([
    for fw_key, fw in local.azure_firewalls : {
      for diag_key, diag in coalesce(fw.public_ip_diagnostic_settings, {}) :
      "${fw_key}/${diag_key}" => merge(diag, {
        firewall = fw_key
        diag_key = diag_key
      })
    }
  ]...)
}

resource "azurerm_public_ip" "firewall" {
  for_each = local.azure_firewalls

  name                = each.value.public_ip_name != null ? each.value.public_ip_name : "${each.key}-firewall-ip"
  location            = coalesce(each.value.location, azurerm_resource_group.this.location)
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = each.value.zones

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_public_ip" "firewall_management" {
  for_each = local.azure_firewalls_with_management_ip

  name                = each.value.management_ip_configuration.public_ip_name != null ? each.value.management_ip_configuration.public_ip_name : "${each.key}-firewall-mgmt-ip"
  location            = coalesce(each.value.location, azurerm_resource_group.this.location)
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = each.value.zones

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_firewall_policy" "this" {
  for_each = local.azure_firewall_policies

  name                     = each.value.policy_name != null ? each.value.policy_name : lower("${var.project_name}-${each.key}-fw-policy-${var.environment}")
  location                 = coalesce(each.value.location, azurerm_resource_group.this.location)
  resource_group_name      = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  sku                      = coalesce(each.value.policy_sku, each.value.sku_tier)
  threat_intelligence_mode = each.value.threat_intel_mode
  private_ip_ranges        = each.value.policy_private_ip_ranges

  dynamic "dns" {
    for_each = each.value.dns != null ? [each.value.dns] : []
    content {
      proxy_enabled = dns.value.proxy_enabled
      servers       = dns.value.servers
    }
  }

  # IDPS is a Premium feature; Premium policies always get the block (mode Alert by default)
  dynamic "intrusion_detection" {
    for_each = coalesce(each.value.policy_sku, each.value.sku_tier) == "Premium" ? [each.value.intrusion_detection] : []
    content {
      mode           = intrusion_detection.value.mode
      private_ranges = intrusion_detection.value.private_ranges

      # Pins one signature to Off/Alert/Deny and leaves every other signature enforcing
      dynamic "signature_overrides" {
        for_each = coalesce(intrusion_detection.value.signature_overrides, [])
        content {
          id    = signature_overrides.value.id
          state = signature_overrides.value.state
        }
      }

      # Exempts matching traffic from IDPS inspection entirely
      dynamic "traffic_bypass" {
        for_each = coalesce(intrusion_detection.value.traffic_bypass, [])
        content {
          name                  = traffic_bypass.value.name
          protocol              = traffic_bypass.value.protocol
          description           = traffic_bypass.value.description
          source_addresses      = traffic_bypass.value.source_addresses
          source_ip_groups      = traffic_bypass.value.source_ip_groups
          destination_addresses = traffic_bypass.value.destination_addresses
          destination_ip_groups = traffic_bypass.value.destination_ip_groups
          destination_ports     = traffic_bypass.value.destination_ports
        }
      }
    }
  }

  # Only emitted when something is listed: Azure does not persist an empty
  # allowlist, so an empty block would show as a perpetual in-place diff.
  dynamic "threat_intelligence_allowlist" {
    for_each = (
      length(coalesce(try(each.value.threat_intelligence_allowlist.fqdns, null), [])) +
      length(coalesce(try(each.value.threat_intelligence_allowlist.ip_addresses, null), []))
    ) > 0 ? [each.value.threat_intelligence_allowlist] : []
    content {
      fqdns        = threat_intelligence_allowlist.value.fqdns
      ip_addresses = threat_intelligence_allowlist.value.ip_addresses
    }
  }

  dynamic "insights" {
    for_each = each.value.insights != null ? [each.value.insights] : []
    content {
      default_log_analytics_workspace_id = insights.value.log_analytics_workspace_key != null ? local.log_analytics_workspace_ids[insights.value.log_analytics_workspace_key] : insights.value.log_analytics_workspace_id
      enabled                            = insights.value.enabled
      retention_in_days                  = insights.value.retention_in_days
    }
  }

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_firewall" "this" {
  for_each = local.azure_firewalls

  name                = local.azure_firewall_names[each.key]
  location            = coalesce(each.value.location, azurerm_resource_group.this.location)
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  sku_name            = each.value.sku_name
  sku_tier            = each.value.sku_tier
  threat_intel_mode   = each.value.threat_intel_mode
  zones               = each.value.zones
  firewall_policy_id  = each.value.firewall_policy_id != null ? each.value.firewall_policy_id : azurerm_firewall_policy.this[each.key].id

  ip_configuration {
    name                 = "${each.key}-azurefirewall-ipconfig"
    subnet_id            = each.value.subnet_key != null ? local.subnet_ids[each.value.subnet_key] : each.value.subnet_id
    public_ip_address_id = azurerm_public_ip.firewall[each.key].id
  }

  dynamic "management_ip_configuration" {
    for_each = each.value.management_ip_configuration != null ? [each.value.management_ip_configuration] : []
    content {
      name                 = "${each.key}-azurefirewall-mgmt-ipconfig"
      subnet_id            = management_ip_configuration.value.subnet_key != null ? local.subnet_ids[management_ip_configuration.value.subnet_key] : management_ip_configuration.value.subnet_id
      public_ip_address_id = azurerm_public_ip.firewall_management[each.key].id
    }
  }

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

# --- Rule collection groups (one per rule type, per firewall policy) ---
# Collections and rules are nested blocks, so renaming a rule or a collection is
# an in-place update. Group priorities are fixed and mirror Azure's processing
# order: DNAT -> network -> application.

resource "azurerm_firewall_policy_rule_collection_group" "dnat" {
  for_each = local.azure_firewall_dnat_rules

  name               = "${each.key}-dnat-rules"
  firewall_policy_id = azurerm_firewall_policy.this[each.key].id
  priority           = 100

  dynamic "nat_rule_collection" {
    for_each = each.value.rules.dnat_rule_collections
    content {
      name     = coalesce(nat_rule_collection.value.name, nat_rule_collection.key)
      priority = nat_rule_collection.value.priority
      action   = nat_rule_collection.value.action

      dynamic "rule" {
        for_each = nat_rule_collection.value.rules
        content {
          name                = coalesce(rule.value.name, rule.key)
          description         = rule.value.description
          protocols           = rule.value.protocols
          source_addresses    = rule.value.source_addresses
          source_ip_groups    = rule.value.source_ip_groups
          destination_address = rule.value.destination_address != null ? rule.value.destination_address : azurerm_public_ip.firewall[each.key].ip_address
          destination_ports   = rule.value.destination_ports
          translated_address  = rule.value.translated_address
          translated_fqdn     = rule.value.translated_fqdn
          translated_port     = rule.value.translated_port
        }
      }
    }
  }
}

resource "azurerm_firewall_policy_rule_collection_group" "network" {
  for_each = local.azure_firewall_network_rules

  name               = "${each.key}-network-rules"
  firewall_policy_id = azurerm_firewall_policy.this[each.key].id
  priority           = 200

  dynamic "network_rule_collection" {
    for_each = each.value.rules.network_rule_collections
    content {
      name     = coalesce(network_rule_collection.value.name, network_rule_collection.key)
      priority = network_rule_collection.value.priority
      action   = network_rule_collection.value.action

      dynamic "rule" {
        for_each = network_rule_collection.value.rules
        content {
          name                  = coalesce(rule.value.name, rule.key)
          description           = rule.value.description
          protocols             = rule.value.protocols
          source_addresses      = rule.value.source_addresses
          source_ip_groups      = rule.value.source_ip_groups
          destination_addresses = rule.value.destination_addresses
          destination_ip_groups = rule.value.destination_ip_groups
          destination_fqdns     = rule.value.destination_fqdns
          destination_ports     = rule.value.destination_ports
        }
      }
    }
  }

  depends_on = [azurerm_firewall_policy_rule_collection_group.dnat]
}

resource "azurerm_firewall_policy_rule_collection_group" "application" {
  for_each = local.azure_firewall_application_rules

  name               = "${each.key}-application-rules"
  firewall_policy_id = azurerm_firewall_policy.this[each.key].id
  priority           = 300

  dynamic "application_rule_collection" {
    for_each = each.value.rules.application_rule_collections
    content {
      name     = coalesce(application_rule_collection.value.name, application_rule_collection.key)
      priority = application_rule_collection.value.priority
      action   = application_rule_collection.value.action

      dynamic "rule" {
        for_each = application_rule_collection.value.rules
        content {
          name                  = coalesce(rule.value.name, rule.key)
          description           = rule.value.description
          source_addresses      = rule.value.source_addresses
          source_ip_groups      = rule.value.source_ip_groups
          destination_fqdns     = rule.value.destination_fqdns
          destination_fqdn_tags = rule.value.destination_fqdn_tags
          destination_urls      = rule.value.destination_urls
          destination_addresses = rule.value.destination_addresses
          web_categories        = rule.value.web_categories
          terminate_tls         = rule.value.terminate_tls

          dynamic "protocols" {
            for_each = coalesce(rule.value.protocols, [])
            content {
              type = protocols.value.type
              port = protocols.value.port
            }
          }
        }
      }
    }
  }

  depends_on = [azurerm_firewall_policy_rule_collection_group.network]
}

resource "azurerm_monitor_diagnostic_setting" "azure_firewall" {
  for_each = local.azure_firewall_diagnostic_settings

  name               = each.value.name != null ? each.value.name : "${var.project_name}-${each.value.firewall}-fw-${var.environment}-${local.location_abbreviation}-${each.value.diag_key}-diagnostic"
  target_resource_id = azurerm_firewall.this[each.value.firewall].id

  log_analytics_workspace_id     = each.value.log_analytics_workspace_key != null ? local.log_analytics_workspace_ids[each.value.log_analytics_workspace_key] : each.value.log_analytics_workspace_id
  storage_account_id             = each.value.storage_account_id
  eventhub_name                  = each.value.eventhub_namespace
  eventhub_authorization_rule_id = each.value.eventhub_authorization_rule_id

  dynamic "enabled_log" {
    for_each = { for cat, enabled in each.value.log_categories : cat => enabled if enabled == true && cat != "AllMetrics" }
    content {
      category = enabled_log.key
    }
  }

  dynamic "enabled_metric" {
    for_each = try(each.value.log_categories.AllMetrics, false) == true ? ["AllMetrics"] : []
    content {
      category = enabled_metric.value
    }
  }
}

resource "azurerm_monitor_diagnostic_setting" "azure_firewall_public_ip" {
  for_each = local.azure_firewall_public_ip_diagnostic_settings

  name               = each.value.name != null ? each.value.name : "${var.project_name}-${each.value.firewall}-fw-pip-${var.environment}-${local.location_abbreviation}-${each.value.diag_key}-diagnostic"
  target_resource_id = azurerm_public_ip.firewall[each.value.firewall].id

  log_analytics_workspace_id     = each.value.log_analytics_workspace_key != null ? local.log_analytics_workspace_ids[each.value.log_analytics_workspace_key] : each.value.log_analytics_workspace_id
  storage_account_id             = each.value.storage_account_id
  eventhub_name                  = each.value.eventhub_namespace
  eventhub_authorization_rule_id = each.value.eventhub_authorization_rule_id

  dynamic "enabled_log" {
    for_each = { for cat, enabled in each.value.log_categories : cat => enabled if enabled == true && cat != "AllMetrics" }
    content {
      category = enabled_log.key
    }
  }

  dynamic "enabled_metric" {
    for_each = try(each.value.log_categories.AllMetrics, false) == true ? ["AllMetrics"] : []
    content {
      category = enabled_metric.value
    }
  }
}
