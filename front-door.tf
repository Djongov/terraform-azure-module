locals {
  front_doors = var.front_doors != null ? var.front_doors : {}

  front_door_names = {
    for k, v in local.front_doors : k => v.name != null ? v.name : lower("${var.project_name}-${k}-fd-${var.environment}")
  }

  # Sub-resources are flattened to "<front door key>/<sub key>" so they can be referenced within a profile
  front_door_endpoints = merge([
    for fd_key, fd in local.front_doors : {
      for ep_key, ep in fd.endpoints : "${fd_key}/${ep_key}" => merge(ep, { fd_key = fd_key, ep_key = ep_key })
    }
  ]...)

  front_door_key_vault_access = merge([
    for fd_key, fd in local.front_doors : {
      for kv_key, kv in fd.key_vault_access : "${fd_key}/${kv_key}" => merge(kv, { fd_key = fd_key })
    }
  ]...)

  front_door_secrets = merge([
    for fd_key, fd in local.front_doors : {
      for s_key, s in fd.secrets : "${fd_key}/${s_key}" => merge(s, { fd_key = fd_key, s_key = s_key })
    }
  ]...)

  front_door_custom_domains = merge([
    for fd_key, fd in local.front_doors : {
      for d_key, d in fd.custom_domains : "${fd_key}/${d_key}" => merge(d, {
        fd_key    = fd_key
        d_key     = d_key
        host_name = coalesce(d.host_name, d_key)
      })
    }
  ]...)

  front_door_origin_groups = merge([
    for fd_key, fd in local.front_doors : {
      for og_key, og in fd.origin_groups : "${fd_key}/${og_key}" => merge(og, { fd_key = fd_key, og_key = og_key })
    }
  ]...)

  front_door_origins = merge(flatten([
    for fd_key, fd in local.front_doors : [
      for og_key, og in fd.origin_groups : {
        for o_key, o in og.origins : "${fd_key}/${og_key}/${o_key}" => merge(o, {
          fd_key = fd_key
          og_key = og_key
          o_key  = o_key
        })
      }
    ]
  ])...)

  front_door_rule_sets = merge([
    for fd_key, fd in local.front_doors : {
      for rs_key, rs in fd.rule_sets : "${fd_key}/${rs_key}" => merge(rs, { fd_key = fd_key, rs_key = rs_key })
    }
  ]...)

  front_door_rules = merge(flatten([
    for fd_key, fd in local.front_doors : [
      for rs_key, rs in fd.rule_sets : {
        for r_key, r in rs.rules : "${fd_key}/${rs_key}/${r_key}" => merge(r, {
          fd_key = fd_key
          rs_key = rs_key
          r_key  = r_key
        })
      }
    ]
  ])...)

  front_door_security_headers = { for k, v in local.front_doors : k => v.security_headers if v.security_headers.enabled }

  front_door_routes = merge([
    for fd_key, fd in local.front_doors : {
      for r_key, r in fd.routes : "${fd_key}/${r_key}" => merge(r, { fd_key = fd_key, r_key = r_key })
    }
  ]...)

  # Custom domains attached to at least one route, with the routes that use them
  front_door_custom_domain_routes = {
    for d_key, d in local.front_door_custom_domains : d_key => [
      for r_key, r in local.front_door_routes : r_key if r.fd_key == d.fd_key && contains(r.custom_domain_keys, d.d_key)
    ]
  }

  front_door_security_policies = merge([
    for fd_key, fd in local.front_doors : {
      for p_key, p in fd.security_policies : "${fd_key}/${p_key}" => merge(p, { fd_key = fd_key, p_key = p_key })
    }
  ]...)

  front_door_diagnostic_settings = merge([
    for fd_key, fd in local.front_doors : {
      for diag_key, diag in fd.diagnostic_settings : "${fd_key}/${diag_key}" => merge(diag, {
        fd_key   = fd_key
        diag_key = diag_key
      })
    }
  ]...)

}

resource "azurerm_cdn_frontdoor_profile" "this" {
  for_each = local.front_doors

  name                     = local.front_door_names[each.key]
  resource_group_name      = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  sku_name                 = each.value.sku_name
  response_timeout_seconds = each.value.response_timeout_seconds

  dynamic "identity" {
    for_each = each.value.identity.type != "None" ? [each.value.identity] : []
    content {
      type         = identity.value.type
      identity_ids = identity.value.identity_ids
    }
  }

  dynamic "log_scrubbing_rule" {
    for_each = toset(each.value.log_scrubbing_match_variables)
    content {
      match_variable = log_scrubbing_rule.value
    }
  }

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}

resource "azurerm_monitor_diagnostic_setting" "front_door" {
  for_each = local.front_door_diagnostic_settings

  name               = each.value.name != null ? each.value.name : "${local.front_door_names[each.value.fd_key]}-${each.value.diag_key}-diagnostic"
  target_resource_id = azurerm_cdn_frontdoor_profile.this[each.value.fd_key].id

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

resource "azurerm_cdn_frontdoor_endpoint" "this" {
  for_each = local.front_door_endpoints

  name                     = each.value.name != null ? each.value.name : lower("${local.project_short_name}-${each.value.fd_key}-${each.value.ep_key}-${var.environment}")
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.this[each.value.fd_key].id
  enabled                  = each.value.enabled

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}

# Lets the profile's managed identity read certificates from the listed key vaults
resource "azurerm_role_assignment" "front_door_key_vault" {
  for_each = local.front_door_key_vault_access

  scope                = each.value.key_vault_key != null ? local.key_vault_ids[each.value.key_vault_key] : each.value.key_vault_id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_cdn_frontdoor_profile.this[each.value.fd_key].identity[0].principal_id
}

data "azurerm_key_vault_certificate" "front_door" {
  for_each = { for k, v in local.front_door_secrets : k => v if v.key_vault_certificate_id == null }

  name         = each.value.certificate_name
  key_vault_id = each.value.key_vault_key != null ? local.key_vault_ids[each.value.key_vault_key] : each.value.key_vault_id
}

resource "azurerm_cdn_frontdoor_secret" "this" {
  for_each = local.front_door_secrets

  name                     = each.value.name != null ? each.value.name : replace(each.value.s_key, "_", "-")
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.this[each.value.fd_key].id

  secret {
    customer_certificate {
      # A verbatim URI is used as-is (this is how App Service Certificate secrets are referenced);
      # otherwise the key vault certificate looked up by name, versionless unless a version is pinned.
      key_vault_certificate_id = each.value.key_vault_certificate_id != null ? each.value.key_vault_certificate_id : (
        each.value.version == "latest" ? data.azurerm_key_vault_certificate.front_door[each.key].versionless_id : data.azurerm_key_vault_certificate.front_door[each.key].id
      )
    }
  }

  depends_on = [azurerm_role_assignment.front_door_key_vault]
}

resource "azurerm_cdn_frontdoor_custom_domain" "this" {
  for_each = local.front_door_custom_domains

  name                     = each.value.name != null ? each.value.name : replace(replace("${each.value.d_key}-custom-domain", ".", "-"), "*", "wildcard")
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.this[each.value.fd_key].id
  host_name                = each.value.host_name
  dns_zone_id              = each.value.dns_zone_id

  tls {
    certificate_type = each.value.secret_key != null || each.value.cdn_frontdoor_secret_id != null ? "CustomerCertificate" : "ManagedCertificate"
    cdn_frontdoor_secret_id = each.value.secret_key != null ? azurerm_cdn_frontdoor_secret.this["${each.value.fd_key}/${each.value.secret_key}"].id : (
      each.value.cdn_frontdoor_secret_id
    )

    cipher_suite {
      type = each.value.cipher_suite
    }
  }
}

resource "azurerm_cdn_frontdoor_origin_group" "this" {
  for_each = local.front_door_origin_groups

  name                                                      = each.value.name != null ? each.value.name : "${each.value.og_key}-origin-group"
  cdn_frontdoor_profile_id                                  = azurerm_cdn_frontdoor_profile.this[each.value.fd_key].id
  session_affinity_enabled                                  = each.value.session_affinity_enabled
  restore_traffic_time_to_healed_or_new_endpoint_in_minutes = each.value.restore_traffic_time_to_healed_or_new_endpoint_in_minutes

  load_balancing {
    additional_latency_in_milliseconds = each.value.load_balancing.additional_latency_in_milliseconds
    sample_size                        = each.value.load_balancing.sample_size
    successful_samples_required        = each.value.load_balancing.successful_samples_required
  }

  dynamic "health_probe" {
    for_each = each.value.health_probe != null ? [each.value.health_probe] : []
    content {
      protocol            = health_probe.value.protocol
      interval_in_seconds = health_probe.value.interval_in_seconds
      request_type        = health_probe.value.request_type
      path                = health_probe.value.path
    }
  }
}

resource "azurerm_cdn_frontdoor_origin" "this" {
  for_each = local.front_door_origins

  name                           = each.value.name != null ? each.value.name : "${each.value.og_key}-${each.value.o_key}-${var.environment}-origin"
  cdn_frontdoor_origin_group_id  = azurerm_cdn_frontdoor_origin_group.this["${each.value.fd_key}/${each.value.og_key}"].id
  enabled                        = each.value.enabled
  certificate_name_check_enabled = each.value.certificate_name_check_enabled
  host_name                      = each.value.web_app_key != null ? azurerm_linux_web_app.this[each.value.web_app_key].default_hostname : each.value.host_name
  # App Service routes on the Host header, so web app origins default to their own host name
  origin_host_header = each.value.origin_host_header != null ? each.value.origin_host_header : (
    each.value.web_app_key != null ? azurerm_linux_web_app.this[each.value.web_app_key].default_hostname : null
  )
  priority   = each.value.priority
  weight     = each.value.weight
  http_port  = each.value.http_port
  https_port = each.value.https_port

  dynamic "private_link" {
    for_each = each.value.private_link != null ? [each.value.private_link] : []
    content {
      private_link_target_id = private_link.value.target_id
      location               = coalesce(private_link.value.location, azurerm_resource_group.this.location)
      target_type            = private_link.value.target_type
      request_message = private_link.value.request_message != null ? private_link.value.request_message : "Request access for ${
        each.value.web_app_key != null ? azurerm_linux_web_app.this[each.value.web_app_key].default_hostname : each.value.host_name
      }"
    }
  }
}

resource "azurerm_cdn_frontdoor_rule_set" "this" {
  for_each = local.front_door_rule_sets

  name                     = each.value.name != null ? each.value.name : substr(replace(each.value.rs_key, "/[^0-9A-Za-z]/", ""), 0, 60)
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.this[each.value.fd_key].id
}

resource "azurerm_cdn_frontdoor_rule" "this" {
  for_each = local.front_door_rules

  name                      = each.value.name != null ? each.value.name : replace(each.value.r_key, "/[^0-9A-Za-z]/", "")
  cdn_frontdoor_rule_set_id = azurerm_cdn_frontdoor_rule_set.this["${each.value.fd_key}/${each.value.rs_key}"].id
  order                     = each.value.order
  behaviour_on_match        = each.value.behaviour_on_match

  dynamic "conditions" {
    for_each = length(each.value.conditions) > 0 ? [each.value.conditions] : []
    content {
      # values must not be set when the operator is Any
      dynamic "host_name" {
        for_each = [for c in conditions.value : c if c.type == "host_name"]
        content {
          operator   = host_name.value.operator
          values     = host_name.value.operator == "Any" ? null : host_name.value.values
          transforms = host_name.value.transforms
        }
      }
      dynamic "query_string" {
        for_each = [for c in conditions.value : c if c.type == "query_string"]
        content {
          operator   = query_string.value.operator
          values     = query_string.value.operator == "Any" ? null : query_string.value.values
          transforms = query_string.value.transforms
        }
      }
      dynamic "request_body" {
        for_each = [for c in conditions.value : c if c.type == "request_body"]
        content {
          operator   = request_body.value.operator
          values     = request_body.value.operator == "Any" ? null : request_body.value.values
          transforms = request_body.value.transforms
        }
      }
      dynamic "request_file_extension" {
        for_each = [for c in conditions.value : c if c.type == "request_file_extension"]
        content {
          operator   = request_file_extension.value.operator
          values     = request_file_extension.value.operator == "Any" ? null : request_file_extension.value.values
          transforms = request_file_extension.value.transforms
        }
      }
      dynamic "request_filename" {
        for_each = [for c in conditions.value : c if c.type == "request_filename"]
        content {
          operator   = request_filename.value.operator
          values     = request_filename.value.operator == "Any" ? null : request_filename.value.values
          transforms = request_filename.value.transforms
        }
      }
      dynamic "request_path" {
        for_each = [for c in conditions.value : c if c.type == "request_path"]
        content {
          operator   = request_path.value.operator
          values     = request_path.value.operator == "Any" ? null : request_path.value.values
          transforms = request_path.value.transforms
        }
      }
      dynamic "request_url" {
        for_each = [for c in conditions.value : c if c.type == "request_url"]
        content {
          operator   = request_url.value.operator
          values     = request_url.value.operator == "Any" ? null : request_url.value.values
          transforms = request_url.value.transforms
        }
      }
      dynamic "post_argument" {
        for_each = [for c in conditions.value : c if c.type == "post_argument"]
        content {
          name       = post_argument.value.name
          operator   = post_argument.value.operator
          values     = post_argument.value.operator == "Any" ? null : post_argument.value.values
          transforms = post_argument.value.transforms
        }
      }
      dynamic "request_cookies" {
        for_each = [for c in conditions.value : c if c.type == "request_cookies"]
        content {
          name       = request_cookies.value.name
          operator   = request_cookies.value.operator
          values     = request_cookies.value.operator == "Any" ? null : request_cookies.value.values
          transforms = request_cookies.value.transforms
        }
      }
      dynamic "request_header" {
        for_each = [for c in conditions.value : c if c.type == "request_header"]
        content {
          name       = request_header.value.name
          operator   = request_header.value.operator
          values     = request_header.value.operator == "Any" ? null : request_header.value.values
          transforms = request_header.value.transforms
        }
      }
      dynamic "client_port" {
        for_each = [for c in conditions.value : c if c.type == "client_port"]
        content {
          operator = client_port.value.operator
          values   = client_port.value.operator == "Any" ? null : client_port.value.values
        }
      }
      dynamic "device_type" {
        for_each = [for c in conditions.value : c if c.type == "device_type"]
        content {
          operator = device_type.value.operator
          values   = device_type.value.values
        }
      }
      dynamic "http_version" {
        for_each = [for c in conditions.value : c if c.type == "http_version"]
        content {
          operator = http_version.value.operator
          values   = http_version.value.values
        }
      }
      dynamic "remote_address" {
        for_each = [for c in conditions.value : c if c.type == "remote_address"]
        content {
          operator = remote_address.value.operator
          values   = remote_address.value.values
        }
      }
      dynamic "request_method" {
        for_each = [for c in conditions.value : c if c.type == "request_method"]
        content {
          operator = request_method.value.operator
          values   = request_method.value.values
        }
      }
      dynamic "request_scheme" {
        for_each = [for c in conditions.value : c if c.type == "request_scheme"]
        content {
          operator = request_scheme.value.operator
          values   = request_scheme.value.values
        }
      }
      dynamic "server_port" {
        for_each = [for c in conditions.value : c if c.type == "server_port"]
        content {
          operator = server_port.value.operator
          values   = server_port.value.operator == "Any" ? null : server_port.value.values
        }
      }
      dynamic "socket_address" {
        for_each = [for c in conditions.value : c if c.type == "socket_address"]
        content {
          operator = socket_address.value.operator
          values   = socket_address.value.values
        }
      }
      dynamic "ssl_protocol" {
        for_each = [for c in conditions.value : c if c.type == "ssl_protocol"]
        content {
          operator = ssl_protocol.value.operator
          values   = ssl_protocol.value.values
        }
      }
    }
  }

  actions {
    dynamic "modify_request_header" {
      for_each = each.value.actions.modify_request_header
      content {
        operator     = modify_request_header.value.operator
        header_name  = modify_request_header.value.header_name
        header_value = modify_request_header.value.header_value
      }
    }

    dynamic "modify_response_header" {
      for_each = each.value.actions.modify_response_header
      content {
        operator     = modify_response_header.value.operator
        header_name  = modify_response_header.value.header_name
        header_value = modify_response_header.value.header_value
      }
    }

    dynamic "url_redirect" {
      for_each = each.value.actions.url_redirect != null ? [each.value.actions.url_redirect] : []
      content {
        redirect_type         = url_redirect.value.redirect_type
        redirect_protocol     = url_redirect.value.redirect_protocol
        destination_host_name = url_redirect.value.destination_host_name
        destination_path      = url_redirect.value.destination_path
        destination_fragment  = url_redirect.value.destination_fragment
        query_string          = url_redirect.value.query_string
      }
    }

    dynamic "url_rewrite" {
      for_each = each.value.actions.url_rewrite != null ? [each.value.actions.url_rewrite] : []
      content {
        source_pattern                  = url_rewrite.value.source_pattern
        destination_path                = url_rewrite.value.destination_path
        preserve_unmatched_path_enabled = url_rewrite.value.preserve_unmatched_path_enabled
      }
    }

    dynamic "route_configuration_override" {
      for_each = each.value.actions.route_configuration_override != null ? [each.value.actions.route_configuration_override] : []
      content {
        dynamic "origin_group" {
          for_each = route_configuration_override.value.origin_group_key != null || route_configuration_override.value.origin_group_id != null ? [1] : []
          content {
            cdn_frontdoor_origin_group_id = route_configuration_override.value.origin_group_key != null ? azurerm_cdn_frontdoor_origin_group.this["${each.value.fd_key}/${route_configuration_override.value.origin_group_key}"].id : route_configuration_override.value.origin_group_id
            forwarding_protocol           = route_configuration_override.value.forwarding_protocol
          }
        }

        caching {
          behaviour               = route_configuration_override.value.caching.behaviour
          compression_enabled     = route_configuration_override.value.caching.compression_enabled
          duration                = route_configuration_override.value.caching.duration
          query_string_behaviour  = route_configuration_override.value.caching.query_string_behaviour
          query_string_parameters = route_configuration_override.value.caching.query_string_parameters
        }
      }
    }
  }

  depends_on = [azurerm_cdn_frontdoor_origin_group.this, azurerm_cdn_frontdoor_origin.this]
}

# Built-in security headers rule set, attached to every route of the profile
resource "azurerm_cdn_frontdoor_rule_set" "security_headers" {
  for_each = local.front_door_security_headers

  name                     = each.value.name
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.this[each.key].id
}

resource "azurerm_cdn_frontdoor_rule" "security_headers" {
  for_each = local.front_door_security_headers

  name                      = "CommonSecurityHeaders"
  cdn_frontdoor_rule_set_id = azurerm_cdn_frontdoor_rule_set.security_headers[each.key].id
  order                     = 1

  actions {
    modify_response_header {
      operator     = "Overwrite"
      header_name  = "X-Content-Type-Options"
      header_value = "nosniff"
    }
    modify_response_header {
      operator     = "Overwrite"
      header_name  = "Referrer-Policy"
      header_value = each.value.referrer_policy
    }
    modify_response_header {
      operator     = "Overwrite"
      header_name  = "X-XSS-Protection"
      header_value = "0"
    }
    modify_response_header {
      operator     = "Overwrite"
      header_name  = "Permissions-Policy"
      header_value = each.value.permissions_policy
    }
    modify_response_header {
      operator     = "Overwrite"
      header_name  = "X-Permitted-Cross-Domain-Policies"
      header_value = "none"
    }
  }

  depends_on = [azurerm_cdn_frontdoor_origin_group.this, azurerm_cdn_frontdoor_origin.this]
}

resource "azurerm_cdn_frontdoor_rule" "security_headers_https" {
  for_each = { for k, v in local.front_door_security_headers : k => v if v.strict_transport_security != null }

  name                      = "CommonSecurityHeadersHTTPSOnly"
  cdn_frontdoor_rule_set_id = azurerm_cdn_frontdoor_rule_set.security_headers[each.key].id
  order                     = 3

  conditions {
    request_scheme {
      operator = "Equal"
      values   = ["HTTPS"]
    }
  }

  actions {
    modify_response_header {
      operator     = "Overwrite"
      header_name  = "Strict-Transport-Security"
      header_value = each.value.strict_transport_security
    }
  }

  depends_on = [azurerm_cdn_frontdoor_origin_group.this, azurerm_cdn_frontdoor_origin.this]
}

resource "azurerm_cdn_frontdoor_rule" "security_headers_remove" {
  for_each = { for k, v in local.front_door_security_headers : k => v if length(v.remove_headers) > 0 }

  name                      = "DeleteHeaders"
  cdn_frontdoor_rule_set_id = azurerm_cdn_frontdoor_rule_set.security_headers[each.key].id
  order                     = 4

  actions {
    dynamic "modify_response_header" {
      for_each = each.value.remove_headers
      content {
        operator    = "Delete"
        header_name = modify_response_header.value
      }
    }
  }

  depends_on = [azurerm_cdn_frontdoor_origin_group.this, azurerm_cdn_frontdoor_origin.this]
}

resource "azurerm_cdn_frontdoor_route" "this" {
  for_each = local.front_door_routes

  name                          = each.value.name != null ? each.value.name : "${each.value.r_key}-route"
  cdn_frontdoor_endpoint_id     = azurerm_cdn_frontdoor_endpoint.this["${each.value.fd_key}/${each.value.endpoint_key}"].id
  cdn_frontdoor_origin_group_id = azurerm_cdn_frontdoor_origin_group.this["${each.value.fd_key}/${each.value.origin_group_key}"].id
  # Also makes the route wait for its origins; Front Door rejects a route whose origin group is empty
  cdn_frontdoor_origin_ids = [
    for o_key in coalesce(each.value.origin_keys, keys(local.front_doors[each.value.fd_key].origin_groups[each.value.origin_group_key].origins)) :
    azurerm_cdn_frontdoor_origin.this["${each.value.fd_key}/${each.value.origin_group_key}/${o_key}"].id
  ]
  cdn_frontdoor_origin_path = each.value.origin_path
  enabled                   = each.value.enabled
  patterns_to_match         = each.value.patterns_to_match
  supported_protocols       = each.value.supported_protocols
  forwarding_protocol       = each.value.forwarding_protocol
  https_redirect_enabled    = each.value.https_redirect_enabled
  link_to_default_domain    = each.value.link_to_default_domain != null ? each.value.link_to_default_domain : length(each.value.custom_domain_keys) == 0

  cdn_frontdoor_custom_domain_ids = [
    for d_key in each.value.custom_domain_keys : azurerm_cdn_frontdoor_custom_domain.this["${each.value.fd_key}/${d_key}"].id
  ]

  cdn_frontdoor_rule_set_ids = concat(
    contains(keys(local.front_door_security_headers), each.value.fd_key) ? [azurerm_cdn_frontdoor_rule_set.security_headers[each.value.fd_key].id] : [],
    [for rs_key in each.value.rule_set_keys : azurerm_cdn_frontdoor_rule_set.this["${each.value.fd_key}/${rs_key}"].id],
    each.value.rule_set_ids,
  )

  dynamic "cache" {
    for_each = each.value.cache != null ? [each.value.cache] : []
    content {
      query_string_caching_behavior = cache.value.query_string_caching_behavior
      query_strings                 = cache.value.query_strings
      compression_enabled           = cache.value.compression_enabled
      content_types_to_compress     = cache.value.content_types_to_compress
    }
  }

  # Rules must exist before a route references their rule set
  depends_on = [
    azurerm_cdn_frontdoor_rule.this,
    azurerm_cdn_frontdoor_rule.security_headers,
    azurerm_cdn_frontdoor_rule.security_headers_https,
    azurerm_cdn_frontdoor_rule.security_headers_remove,
  ]
}

resource "azurerm_cdn_frontdoor_custom_domain_association" "this" {
  for_each = { for k, routes in local.front_door_custom_domain_routes : k => routes if length(routes) > 0 }

  cdn_frontdoor_custom_domain_id = azurerm_cdn_frontdoor_custom_domain.this[each.key].id
  cdn_frontdoor_route_ids        = [for r_key in each.value : azurerm_cdn_frontdoor_route.this[r_key].id]
}

# A security policy cannot exist without at least one associated domain. To remove the last domain of a
# policy, remove the security policy first (or in the same change), then the domain.
resource "azurerm_cdn_frontdoor_security_policy" "this" {
  for_each = local.front_door_security_policies

  name                     = each.value.name != null ? each.value.name : "${each.value.p_key}-security-policy"
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.this[each.value.fd_key].id

  security_policies {
    firewall {
      cdn_frontdoor_firewall_policy_id = each.value.waf_policy_key != null ? azurerm_cdn_frontdoor_firewall_policy.this[each.value.waf_policy_key].id : each.value.waf_policy_id

      association {
        patterns_to_match = each.value.patterns_to_match

        dynamic "domain" {
          for_each = concat(
            [for d_key in each.value.custom_domain_keys : azurerm_cdn_frontdoor_custom_domain.this["${each.value.fd_key}/${d_key}"].id],
            [for ep_key in each.value.endpoint_keys : azurerm_cdn_frontdoor_endpoint.this["${each.value.fd_key}/${ep_key}"].id],
          )
          content {
            cdn_frontdoor_domain_id = domain.value
          }
        }
      }
    }
  }

  lifecycle {
    # The provider reports a perpetual diff on the firewall policy ID that would replace the security policy on
    # every plan. Side effect: to switch the attached WAF policy, replace the security policy (e.g. -replace).
    ignore_changes = [security_policies[0].firewall[0].cdn_frontdoor_firewall_policy_id]
  }
}
