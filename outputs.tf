
# ======================================================================
# Networking (firewall, DNS resolver, point-to-site VPN)
# ======================================================================

output "azure_firewall_ids" {
  description = "Azure Firewall IDs, keyed like var.azure_firewalls."
  value       = { for k, v in azurerm_firewall.this : k => v.id }
}

output "azure_firewall_private_ip_addresses" {
  description = "Private IP of each Azure Firewall (use as next hop in route tables), keyed like var.azure_firewalls."
  value       = { for k, v in azurerm_firewall.this : k => v.ip_configuration[0].private_ip_address }
}

output "azure_firewall_public_ip_addresses" {
  description = "Public IP of each Azure Firewall, keyed like var.azure_firewalls."
  value       = { for k, v in azurerm_public_ip.firewall : k => v.ip_address }
}

output "azure_firewall_policy_ids" {
  description = "Firewall policy ID attached to each Azure Firewall (created or existing), keyed like var.azure_firewalls."
  value       = { for k, v in azurerm_firewall.this : k => v.firewall_policy_id }
}

output "private_dns_resolver_ids" {
  description = "DNS Private Resolver IDs, keyed like var.private_dns_resolvers."
  value       = { for k, v in azurerm_private_dns_resolver.this : k => v.id }
}

output "private_dns_resolver_inbound_endpoint_ip_addresses" {
  description = "Private IP of each inbound endpoint (use as DNS server for on-premises or peered networks), keyed \"<resolver_key>/<endpoint_key>\"."
  value       = { for k, v in azurerm_private_dns_resolver_inbound_endpoint.this : k => v.ip_configurations[0].private_ip_address }
}

output "private_dns_resolver_outbound_endpoint_ids" {
  description = "Outbound endpoint IDs, keyed \"<resolver_key>/<endpoint_key>\"."
  value       = { for k, v in azurerm_private_dns_resolver_outbound_endpoint.this : k => v.id }
}

output "private_dns_resolver_forwarding_ruleset_ids" {
  description = "DNS forwarding ruleset IDs (link vnets elsewhere to these), keyed like var.private_dns_resolvers."
  value       = { for k, v in azurerm_private_dns_resolver_dns_forwarding_ruleset.this : k => v.id }
}

output "aad_point_to_site_vpn_gateway_ids" {
  description = "Point-to-site VPN gateway IDs, keyed like var.aad_point_to_site_vpns."
  value       = { for k, v in azurerm_point_to_site_vpn_gateway.aad_p2s : k => v.id }
}

output "aad_point_to_site_vpn_virtual_hub_ids" {
  description = "Virtual hub IDs, keyed like var.aad_point_to_site_vpns."
  value       = { for k, v in azurerm_virtual_hub.aad_p2s : k => v.id }
}

output "aad_point_to_site_vpn_virtual_wan_ids" {
  description = "Virtual WAN IDs, keyed like var.aad_point_to_site_vpns."
  value       = { for k, v in azurerm_virtual_wan.aad_p2s : k => v.id }
}

# ======================================================================
# Compute
# ======================================================================

output "linux_virtual_machines" {
  description = "Linux VMs: ID, name, private and public IP, system-assigned identity principal ID and the key vault secret names holding the SSH private key and passphrase."
  value = {
    for k, v in azurerm_linux_virtual_machine.this : k => {
      id                        = v.id
      name                      = v.name
      private_ip_address        = v.private_ip_address
      public_ip_address         = try(azurerm_public_ip.linux_vm[k].ip_address, null)
      principal_id              = try(v.identity[0].principal_id, null)
      ssh_private_key_secret    = azurerm_key_vault_secret.linux_vm_private_key[k].name
      ssh_key_passphrase_secret = try(azurerm_key_vault_secret.linux_vm_ssh_key_passphrase[k].name, null)
    }
  }
}

output "windows_virtual_machines" {
  description = "Windows VMs: ID, name, private and public IP, public FQDN, system-assigned identity principal ID and the key vault secret name holding the administrator password."
  value = {
    for k, v in azurerm_windows_virtual_machine.this : k => {
      id                    = v.id
      name                  = v.name
      private_ip_address    = v.private_ip_address
      public_ip_address     = try(azurerm_public_ip.windows_vm[k].ip_address, null)
      public_fqdn           = try(azurerm_public_ip.windows_vm[k].fqdn, null)
      principal_id          = try(v.identity[0].principal_id, null)
      admin_password_secret = azurerm_key_vault_secret.windows_vm_password[k].name
    }
  }
}

output "maintenance_configuration_ids" {
  description = "Maintenance configuration IDs, keyed like var.maintenance_configurations."
  value       = local.maintenance_configuration_ids
}

# ======================================================================
# Data services
# ======================================================================

output "postgresql_flexible_servers" {
  description = "PostgreSQL flexible servers (primaries and replicas) by key: id, name, fqdn, administrator login and the key vault secret holding the password."
  value = {
    for k, v in merge(azurerm_postgresql_flexible_server.this, azurerm_postgresql_flexible_server.replica) :
    k => {
      id                               = v.id
      name                             = v.name
      fqdn                             = v.fqdn
      administrator_login              = v.administrator_login
      administrator_password_secret_id = try(azurerm_key_vault_secret.postgres_password[k].versionless_id, null)
      identity_principal_id            = try(v.identity[0].principal_id, null)
      private_endpoint_ip_address      = try(azurerm_private_endpoint.postgres[k].private_service_connection[0].private_ip_address, null)
    }
  }
}

output "postgresql_server_passwords" {
  description = "Generated PostgreSQL administrator passwords by server key (replicas inherit the source server's)."
  value       = local.postgresql_admin_passwords
  sensitive   = true
}

output "postgresql_databases" {
  description = "PostgreSQL database IDs by \"<server_key>-<database_key>\"."
  value       = { for k, v in azurerm_postgresql_flexible_server_database.this : k => v.id }
}

output "mysql_flexible_servers" {
  description = "MySQL flexible servers by key: id, name, fqdn, administrator login and the key vault secret holding the password."
  value = {
    for k, v in azurerm_mysql_flexible_server.this :
    k => {
      id                               = v.id
      name                             = v.name
      fqdn                             = v.fqdn
      administrator_login              = v.administrator_login
      administrator_password_secret_id = azurerm_key_vault_secret.mysql_password[k].versionless_id
      private_endpoint_ip_address      = try(azurerm_private_endpoint.mysql[k].private_service_connection[0].private_ip_address, null)
    }
  }
}

output "mysql_server_passwords" {
  description = "Generated MySQL administrator passwords by server key."
  value       = { for k, v in random_password.mysql_server : k => v.result }
  sensitive   = true
}

output "redis_cache_servers" {
  description = "Azure Cache for Redis instances by key: id, name, hostname and TLS port."
  value = {
    for k, v in azurerm_redis_cache.this :
    k => {
      id                          = v.id
      name                        = v.name
      hostname                    = v.hostname
      ssl_port                    = v.ssl_port
      private_endpoint_ip_address = try(azurerm_private_endpoint.redis[k].private_service_connection[0].private_ip_address, null)
    }
  }
}

output "managed_redis_clusters" {
  description = "Azure Managed Redis clusters by key: id, name, hostname, port and the key vault secrets holding the access keys (when enabled)."
  value = {
    for k, v in azurerm_managed_redis.this :
    k => {
      id                             = v.id
      name                           = v.name
      hostname                       = v.hostname
      port                           = v.default_database[0].port
      primary_access_key_secret_id   = try(azurerm_key_vault_secret.managed_redis_access_key["${k}-primary"].versionless_id, null)
      secondary_access_key_secret_id = try(azurerm_key_vault_secret.managed_redis_access_key["${k}-secondary"].versionless_id, null)
      private_endpoint_ip_address    = try(azurerm_private_endpoint.managed_redis[k].private_service_connection[0].private_ip_address, null)
    }
  }
}

output "event_hub_namespaces" {
  description = "Event Hubs namespaces by key: id, name and the IDs of their event hubs by event hub key."
  value = {
    for k, v in azurerm_eventhub_namespace.this :
    k => {
      id   = v.id
      name = v.name
      event_hubs = {
        for hk, h in azurerm_eventhub.this : local.event_hubs[hk].event_hub_key => { id = h.id, name = h.name }
        if local.event_hubs[hk].namespace_key == k
      }
    }
  }
}

# ======================================================================
# App Service
# ======================================================================

# ================= App Service plans =================
output "app_service_plan_ids" {
  description = "App Service plan resource IDs, per app_service_plans key."
  value       = { for k, v in azurerm_service_plan.this : k => v.id }
}

# ================= Linux web apps =================
output "linux_web_apps" {
  description = "Linux web apps, per web_apps key: ID, name, default hostname, outbound IPs and identity principal ID."
  value = {
    for k, v in azurerm_linux_web_app.this : k => {
      id                                = v.id
      name                              = v.name
      default_hostname                  = v.default_hostname
      outbound_ip_address_list          = v.outbound_ip_address_list
      possible_outbound_ip_address_list = v.possible_outbound_ip_address_list
      principal_id                      = try(v.identity[0].principal_id, null)
    }
  }
}

output "linux_web_app_github_integration_client_ids" {
  description = "Client IDs of the user-assigned identities GitHub Actions logs in with (AZURE_CLIENT_ID), per web_apps key with GitHub source control."
  value       = { for k, v in azurerm_user_assigned_identity.github_integration : k => v.client_id }
}

output "linux_web_app_acr_webhook_uris" {
  description = "Webhook service URIs for web apps using a registry in another subscription (acr_location set) with continuous_deployment. Register these as webhooks on that registry."
  value = {
    for k, v in local.linux_web_apps_with_registry :
    k => "https://${azurerm_linux_web_app.this[k].site_credential[0].name}:${azurerm_linux_web_app.this[k].site_credential[0].password}@${azurerm_linux_web_app.this[k].name}.scm.azurewebsites.net/api/registry/webhook"
    if v.application_stack.acr_id != null && v.application_stack.acr_location != null && v.application_stack.continuous_deployment == true
  }
  sensitive = true
}

output "linux_web_app_custom_domain_cname_records" {
  description = "CNAME records to create in DNS for each custom domain: map of custom_domain => default hostname of the web app."
  value = {
    for item in local.linux_web_apps_with_domains :
    item.domain => azurerm_linux_web_app.this[item.app_key].default_hostname
  }
}

output "linux_web_app_custom_domain_verification_txt_records" {
  description = "TXT records to create in DNS for custom domain ownership verification: map of asuid.<custom_domain> => custom_domain_verification_id of the web app."
  value = {
    for item in local.linux_web_apps_with_domains :
    "asuid.${item.domain}" => azurerm_linux_web_app.this[item.app_key].custom_domain_verification_id
  }
  sensitive = true
}

# ================= Linux function apps =================
output "linux_function_apps" {
  description = "Linux function apps, per function_apps key, with key properties."
  value = {
    for k, v in azurerm_linux_function_app.this : k => {
      id                             = v.id
      name                           = v.name
      default_hostname               = v.default_hostname
      outbound_ip_addresses          = v.outbound_ip_addresses
      possible_outbound_ip_addresses = v.possible_outbound_ip_addresses
      identity                       = v.identity
    }
  }
}

output "linux_function_app_names" {
  description = "Linux function app names."
  value       = { for k, v in azurerm_linux_function_app.this : k => v.name }
}

output "linux_function_app_hostnames" {
  description = "Linux function app default hostnames (FQDNs)."
  value       = { for k, v in azurerm_linux_function_app.this : k => v.default_hostname }
}

output "linux_function_app_urls" {
  description = "Linux function app HTTPS URLs."
  value       = { for k, v in azurerm_linux_function_app.this : k => "https://${v.default_hostname}" }
}

output "linux_function_app_ids" {
  description = "Linux function app resource IDs."
  value       = { for k, v in azurerm_linux_function_app.this : k => v.id }
}

# ================= Static web apps =================
output "static_web_apps" {
  description = "Static web apps, per static_web_apps key: ID, name and default hostname."
  value = {
    for k, v in azurerm_static_web_app.this : k => {
      id                = v.id
      name              = v.name
      default_host_name = v.default_host_name
    }
  }
}

output "static_web_app_api_keys" {
  description = "Deployment tokens of the static web apps (for the deployment pipeline)."
  value       = { for k, v in azurerm_static_web_app.this : k => v.api_key }
  sensitive   = true
}

output "static_web_app_custom_domain_validation_tokens" {
  description = "TXT validation tokens for static web app custom domains using dns-txt-token, per \"<app>-<domain>\"."
  value       = { for k, v in azurerm_static_web_app_custom_domain.this : k => v.validation_token }
  sensitive   = true
}

# ================= Logic apps =================
output "logic_apps" {
  description = "Logic App workflows, per logic_apps key: ID, name, access endpoint and identity principal ID."
  value = {
    for k, v in azurerm_logic_app_workflow.this : k => {
      id              = v.id
      name            = v.name
      access_endpoint = v.access_endpoint
      principal_id    = try(v.identity[0].principal_id, null)
    }
  }
}

# ================= App Service certificate orders =================
output "app_service_certificate_order_ids" {
  description = "App Service certificate order IDs, per app_service_certificates key."
  value       = { for k, v in azurerm_app_service_certificate_order.this : k => v.id }
}

# ======================================================================
# Front Door
# ======================================================================

output "front_doors" {
  description = "Front Door profiles per front_doors key. `resource_guid` is the value Front Door sends in the X-Azure-FDID header (use it to restrict origins to this profile)."
  value = {
    for k, v in azurerm_cdn_frontdoor_profile.this : k => {
      id            = v.id
      name          = v.name
      resource_guid = v.resource_guid
      principal_id  = try(v.identity[0].principal_id, null)
    }
  }
}

output "front_door_endpoint_host_names" {
  description = "Default host name (<name>-<hash>.azurefd.net) per \"<front door key>/<endpoint key>\"."
  value       = { for k, v in azurerm_cdn_frontdoor_endpoint.this : k => v.host_name }
}

output "front_door_custom_domain_validation_tokens" {
  description = "DNS TXT records that validate custom domains, per \"<front door key>/<custom domain key>\". Only domains awaiting validation appear. Create a TXT record named `dns_txt_record` with value `token`."
  value = {
    for k, v in azurerm_cdn_frontdoor_custom_domain.this : k => {
      host_name      = v.host_name
      dns_txt_record = "_dnsauth.${v.host_name}"
      token          = v.validation_token
    }
    if v.validation_token != ""
  }
}

output "front_door_custom_domain_dns_records" {
  description = "CNAME record to create for each routed custom domain, per \"<front door key>/<custom domain key>\" (target is the endpoint of the first route using the domain)."
  value = {
    for k, routes in local.front_door_custom_domain_routes : k => {
      host_name = azurerm_cdn_frontdoor_custom_domain.this[k].host_name
      cname     = azurerm_cdn_frontdoor_endpoint.this["${local.front_door_routes[routes[0]].fd_key}/${local.front_door_routes[routes[0]].endpoint_key}"].host_name
    }
    if length(routes) > 0
  }
}

output "front_door_waf_policy_ids" {
  description = "Front Door firewall policy ID per front_door_waf_policies key."
  value       = { for k, v in azurerm_cdn_frontdoor_firewall_policy.this : k => v.id }
}

# ======================================================================
# Monitoring (alerts, Application Insights, Grafana)
# ======================================================================

output "application_insights_ids" {
  description = "Application Insights resource IDs, keyed like var.application_insights."
  value       = local.application_insights_ids
}

output "application_insights_app_ids" {
  description = "Application Insights application IDs, keyed like var.application_insights."
  value       = { for k, v in azurerm_application_insights.this : k => v.app_id }
}

output "application_insights_connection_strings" {
  description = "Application Insights connection strings, keyed like var.application_insights."
  value       = local.application_insights_connection_strings
  sensitive   = true
}

output "action_group_ids" {
  description = "Action group IDs, keyed like var.action_groups."
  value       = local.action_group_ids
}

output "azure_monitor_workspace_ids" {
  description = "Azure Monitor workspace IDs, keyed like var.azure_monitor_workspaces."
  value       = local.azure_monitor_workspace_ids
}

output "azure_monitor_workspace_query_endpoints" {
  description = "Azure Monitor workspace Prometheus query endpoints, keyed like var.azure_monitor_workspaces."
  value       = { for k, v in azurerm_monitor_workspace.this : k => v.query_endpoint }
}

output "managed_grafana_endpoints" {
  description = "Managed Grafana endpoints, keyed like var.managed_grafana."
  value       = { for k, v in azurerm_dashboard_grafana.this : k => v.endpoint }
}

output "managed_grafana_principal_ids" {
  description = "Managed Grafana system-assigned identity principal IDs, keyed like var.managed_grafana (null without one)."
  value       = { for k, v in azurerm_dashboard_grafana.this : k => try(v.identity[0].principal_id, null) }
}

# ======================================================================
# Identity, registries, storage and communication
# ======================================================================

# ================= Storage accounts =================

output "storage_accounts" {
  description = "Storage accounts keyed like var.storage_accounts."
  value = {
    for k, v in azurerm_storage_account.this : k => {
      id                    = v.id
      name                  = v.name
      resource_group_name   = v.resource_group_name
      primary_blob_endpoint = v.primary_blob_endpoint
      primary_file_endpoint = v.primary_file_endpoint
      primary_web_endpoint  = v.primary_web_endpoint
    }
  }
}

output "storage_account_private_endpoints" {
  description = "Private endpoints of storage accounts: private IP per endpoint. Keyed by storage account key (private_endpoint) or \"<account>/<endpoint>\" (private_endpoints)."
  value = {
    for k, v in azurerm_private_endpoint.storage : k => {
      id                 = v.id
      private_ip_address = v.private_service_connection[0].private_ip_address
    }
  }
}

# ================= Container registries =================

output "container_registries" {
  description = "Container registries keyed like var.container_registries."
  value = {
    for k, v in azurerm_container_registry.this : k => {
      id                  = v.id
      name                = v.name
      login_server        = v.login_server
      resource_group_name = v.resource_group_name
      principal_id        = try(v.identity[0].principal_id, null)
    }
  }
}

output "container_registry_github_identities" {
  description = "GitHub Actions OIDC identities keyed \"<registry>/<github_oidc key>\". Use client_id with azure/login (plus tenant and subscription IDs)."
  value = {
    for k, v in azurerm_user_assigned_identity.container_registry_github : k => {
      client_id    = v.client_id
      principal_id = v.principal_id
      tenant_id    = v.tenant_id
      subject      = local.container_registry_github_oidc[k].subject
    }
  }
}

# ================= App registrations =================

output "app_registrations" {
  description = "Application registrations keyed like var.app_registrations."
  value = {
    for k, v in azuread_application.this : k => {
      client_id                   = v.client_id
      object_id                   = v.object_id
      service_principal_object_id = azuread_service_principal.this[k].object_id
      app_role_ids                = v.app_role_ids
      oauth2_permission_scope_ids = v.oauth2_permission_scope_ids
    }
  }
}

output "app_registration_secrets" {
  description = "Client secrets keyed \"<app registration>/<secret>\", with the key vault secret ID when stored in a vault."
  sensitive   = true
  value = {
    for k, v in azuread_application_password.this : k => {
      value               = v.value
      end_date            = v.end_date
      key_vault_secret_id = try(azurerm_key_vault_secret.app_registration[k].versionless_id, null)
    }
  }
}

# ================= Communication services =================

output "communication_services" {
  description = "Communication services keyed like var.communication_services."
  value = {
    for k, v in azurerm_communication_service.this : k => {
      id                  = v.id
      name                = v.name
      hostname            = v.hostname
      key_vault_secret_id = try(azurerm_key_vault_secret.communication_service_connection_string[k].versionless_id, null)
    }
  }
}

output "communication_service_connection_strings" {
  description = "Primary connection strings of the communication services, keyed like var.communication_services."
  sensitive   = true
  value       = { for k, v in azurerm_communication_service.this : k => v.primary_connection_string }
}

# ================= Email communication services =================

output "email_communication_services" {
  description = "Email communication services keyed like var.email_communication_services, with their domains and sender addresses."
  value = {
    for k, v in azurerm_email_communication_service.this : k => {
      id = v.id
      domains = {
        for dk, d in azurerm_email_communication_service_domain.this :
        local.email_communication_service_domains[dk].d_key => {
          id                 = d.id
          from_sender_domain = d.from_sender_domain
          sender_addresses = [
            for sk, s in azurerm_email_communication_service_domain_sender_username.this :
            "${s.name}@${d.from_sender_domain}" if local.email_communication_service_sender_usernames[sk].domain_full_key == dk
          ]
        } if local.email_communication_service_domains[dk].ecs_key == k
      }
    }
  }
}

output "email_communication_service_domain_verification" {
  description = "DNS records to add at your DNS provider to verify each email domain (relevant for CustomerManaged domains). Keyed by \"<email_communication_service>/<domain>\"."
  value = {
    for k, d in azurerm_email_communication_service_domain.this : k => {
      domain_management       = d.domain_management
      from_sender_domain      = d.from_sender_domain
      mail_from_sender_domain = d.mail_from_sender_domain
      dns_records = flatten([
        for vr in d.verification_records : concat(
          [for r in vr.domain : merge(r, { record = "domain" })],
          [for r in vr.spf : merge(r, { record = "spf" })],
          [for r in vr.dkim : merge(r, { record = "dkim" })],
          [for r in vr.dkim2 : merge(r, { record = "dkim2" })],
          [for r in vr.dmarc : merge(r, { record = "dmarc" })],
        )
      ])
    }
  }
}
