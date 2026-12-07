subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

front_doors = {
  main = {
    sku_name                 = "Premium_AzureFrontDoor" # Standard_AzureFrontDoor or Premium_AzureFrontDoor (WAF managed rules and Private Link need Premium)
    response_timeout_seconds = 120                      # 16 - 240

    endpoints = {
      web = {} # Name defaults to <project>-<front door key>-<endpoint key>-<environment>
    }

    origin_groups = {
      web = {
        session_affinity_enabled = false
        health_probe             = { protocol = "Https", interval_in_seconds = 100, request_type = "HEAD", path = "/" }
        origins = {
          primary   = { host_name = "www.example.com", priority = 1, weight = 1000 }
          secondary = { host_name = "www.example.org", priority = 2, weight = 1000, enabled = true }
          # Web app created by this module (var.web_apps key); host header defaults to the app's host name
          # app = { web_app_key = "api" }
          # Private Link origin (Premium only)
          # private = {
          #   host_name    = "<app-name>.azurewebsites.net"
          #   private_link = { target_id = "/subscriptions/<subscription-id>/resourceGroups/<rg>/providers/Microsoft.Web/sites/<app-name>", target_type = "sites" }
          # }
        }
      }
    }

    rule_sets = {
      redirects = {
        rules = {
          oldpath = {
            order      = 1
            conditions = [{ type = "request_path", operator = "BeginsWith", values = ["old/"], transforms = ["Lowercase"] }]
            actions = {
              url_redirect = { redirect_type = "PermanentRedirect", redirect_protocol = "Https", destination_path = "/new/" }
            }
          }
          addheader = {
            order              = 2
            behaviour_on_match = "Continue"
            conditions         = [{ type = "request_header", name = "X-Debug", operator = "Any" }]
            actions = {
              modify_response_header = [{ operator = "Append", header_name = "X-Served-By", header_value = "front-door" }]
            }
          }
        }
      }
    }

    # Built-in security headers rule set, attached to every route (enabled by default)
    security_headers = {
      enabled = true
      # permissions_policy        = "camera=(),microphone=(),geolocation=()"
      # strict_transport_security = "max-age=63072000; includeSubDomains"
    }

    routes = {
      web = {
        endpoint_key     = "web"
        origin_group_key = "web"
        rule_set_keys    = ["redirects"]
        # custom_domain_keys   = ["www.example.com"]
        forwarding_protocol    = "HttpsOnly"
        https_redirect_enabled = true
        cache = {
          query_string_caching_behavior = "IgnoreQueryString"
          compression_enabled           = true
          content_types_to_compress     = ["text/html", "text/css", "application/javascript"]
        }
      }
    }

    # WAF association; endpoints and custom domains can both be protected
    security_policies = {
      waf = {
        waf_policy_key = "main"
        endpoint_keys  = ["web"]
        # custom_domain_keys = ["www.example.com"]
      }
    }

    # Custom domains need DNS validation; uncomment with your own domain.
    # custom_domains = {
    #   "www.example.com" = {}                           # Front Door managed certificate
    #   "api.example.com" = { secret_key = "wildcard" }  # Customer certificate from `secrets`
    # }

    # Customer certificates from key vaults
    # secrets = {
    #   wildcard = { key_vault_certificate_id = "https://<vault-name>.vault.azure.net/certificates/<certificate-name>" }
    #   named    = { certificate_name = "<certificate-name>", key_vault_id = "/subscriptions/<subscription-id>/resourceGroups/<rg>/providers/Microsoft.KeyVault/vaults/<vault-name>", version = "latest" }
    # }
    # Grants the profile's managed identity "Key Vault Secrets User" on these vaults
    # key_vault_access = {
    #   certs = { key_vault_id = "/subscriptions/<subscription-id>/resourceGroups/<rg>/providers/Microsoft.KeyVault/vaults/<vault-name>" }
    # }

    # diagnostic_settings = {
    #   logs = {
    #     log_analytics_workspace_id = "/subscriptions/<subscription-id>/resourceGroups/<rg>/providers/Microsoft.OperationalInsights/workspaces/<workspace>"
    #     log_categories = { FrontDoorAccessLog = true, FrontDoorHealthProbeLog = true, FrontDoorWebApplicationFirewallLog = true, AllMetrics = true }
    #   }
    # }
  }
}

front_door_waf_policies = {
  main = {
    mode                              = "Prevention" # Detection or Prevention
    custom_block_response_status_code = 403
    # custom_block_response_body      = "<base64 of your own HTML page>" # Defaults to a minimal page showing {{azure-ref}}
    request_body_check_enabled = true

    custom_rules = {
      ratelimit = {
        priority                       = 100
        type                           = "RateLimitRule"
        action                         = "Block"
        rate_limit_duration_in_minutes = 1
        rate_limit_threshold           = 1000
        match_conditions               = [{ match_variable = "RemoteAddr", operator = "IPMatch", match_values = ["0.0.0.0/0", "::/0"] }]
      }
    }

    # Defaults to Microsoft_DefaultRuleSet 2.2 + Microsoft_BotManagerRuleSet 1.1 when omitted
    managed_rule_sets = {
      default_rule_set = {
        type    = "Microsoft_DefaultRuleSet"
        version = "2.2"
        exclusions = [
          { match_variable = "RequestCookieNames", operator = "Equals", selector = "session" }
        ]
        overrides = {
          SQLI = {
            rules = {
              "942440" = { enabled = true, action = "Log" }
            }
          }
        }
      }
      bot_manager = { type = "Microsoft_BotManagerRuleSet", version = "1.1" }
    }

    log_scrubbing = {
      rules = [{ match_variable = "RequestIPAddress" }]
    }
  }
}

# Module-wide WAF defaults merged into every policy (a policy opts out with include_common_rules = false).
# Leave empty if you don't need them; the samples below are illustrative.
front_door_waf_common_custom_rules = {
  # blockcountries = {
  #   priority         = 10
  #   type             = "MatchRule"
  #   action           = "Block"
  #   match_conditions = [{ match_variable = "RemoteAddr", operator = "GeoMatch", match_values = ["<country-code>"] }]
  # }
  # allowoffice = {
  #   priority         = 5
  #   type             = "MatchRule"
  #   action           = "Allow"
  #   match_conditions = [{ match_variable = "RemoteAddr", operator = "IPMatch", match_values = ["<cidr>"] }]
  # }
}

front_door_waf_common_exclusions = {
  # auth_header = { match_variable = "RequestHeaderNames", operator = "Equals", selector = "Authorization" }
}

front_door_waf_common_rule_group_overrides = {
  # SQLI = {
  #   exclusions = [{ match_variable = "RequestBodyPostArgNames", operator = "Equals", selector = "<field-name>" }]
  #   rules = {
  #     "942430" = { exclusions = [{ match_variable = "RequestCookieNames", operator = "StartsWith", selector = "<cookie-prefix>" }] }
  #   }
  # }
}
