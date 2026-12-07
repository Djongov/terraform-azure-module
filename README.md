# terraform-azure-module

A reusable, company-agnostic Terraform module for Azure. Every resource type is an optional input,
so the same module can deploy a single storage account or a whole environment.

## Requirements

Terraform `>= 1.11`.

| Provider | Version |
| --- | --- |
| hashicorp/azurerm | = 5.16.0 |
| azure/azapi | = 2.14.0 |
| hashicorp/azuread | = 3.10.0 |
| hashicorp/random | = 3.9.1 |
| hashicorp/time | = 0.14.2 |

The module has no provider blocks: configure `azurerm` (and `azuread` when you use Entra lookups) in the calling configuration.
azurerm 5.x no longer registers resource providers automatically; register the ones you need, or set
`resource_providers_to_register` in your provider block.

## Usage

```hcl
module "app" {
  source = "<this module>"

  project_name    = "shop"
  environment     = "dev"
  location        = "westeurope"
  subscription_id = "<subscription id>"

  key_vaults = {
    main = {}
  }
}
```

The module always creates a resource group named `<project_name>-rg-<environment>-<location abbreviation>`;
other resources are created only for the inputs you set.

## Conventions

- **Maps everywhere.** Each input is a map keyed by a name you choose (`key_vaults = { main = { ... } }`).
  The key is used in default resource names; every entry accepts `name` to override the generated name, and most
  accept `resource_group_name`, `location` and `tags`.
- **Naming.** Default names combine `project_name` (or `project_short_name` where Azure limits name length),
  the map key, `environment` and a location abbreviation. Regions outside the built-in abbreviation map need an
  entry in `location_abbreviations`.
- **Referencing resources.** Resources refer to each other either by key (a resource created in the same module
  call) or by ID (an existing resource):

  | Reference | By key | Existing |
  | --- | --- | --- |
  | Subnet | `subnet_key = "<vnet_key>/<subnet_key>"` | `subnet_id` |
  | Private DNS zone | `private_dns_zone_key` | `private_dns_zone_id` |
  | Key vault (to store generated secrets) | `key_vault_key` | `key_vault_id` |
  | Log Analytics workspace | `log_analytics_workspace_key` | `log_analytics_workspace_id` |
  | Storage account | `storage_account_key` | `storage_account_id` |
  | Container registry | `container_registry_key` | `acr_id` |
  | Application Insights | `application_insights_key` | `application_insights_id` |
  | Action group | `action_group_key` | `action_group_id` |

- **Role assignments.** Inputs with `iam = { users, groups, service_principals }` take maps of principal to roles.
  A principal is an object ID, or a name (user principal name for users, display name for groups and service
  principals) that the module looks up in Entra ID.
- **Diagnostic settings** share one shape across resources: a destination (`log_analytics_workspace_key`/`_id`,
  `storage_account_id`, or an event hub) and `log_categories` toggles.
- Optional subscription guard: set `subscription_ids` to the subscriptions a configuration may deploy to.

## Examples

Each folder deploys one resource type (plus the module's resource group and any hard dependency, such as an
App Service plan for a web app). `main.tf` only wires variables into the module; all values live in `dev.tfvars`,
where optional features that need existing resources are shown commented out.

| Area | Example | Module inputs |
| --- | --- | --- |
| Core | [resource-group](examples/resource-group) | (always created) |
| Networking | [virtual-network](examples/virtual-network) | `vnets`, `nat_gateways`, `private_dns_zones` |
| Networking | [nat-gateway](examples/nat-gateway) | `nat_gateways` |
| Networking | [network-watcher](examples/network-watcher) | `network_watchers` |
| Networking | [private-dns-zone](examples/private-dns-zone) | `private_dns_zones` |
| Networking | [private-dns-resolver](examples/private-dns-resolver) | `vnets`, `private_dns_resolvers` |
| Networking | [azure-firewall](examples/azure-firewall) | `vnets`, `azure_firewalls` |
| Networking | [aad-point-to-site-vpn](examples/aad-point-to-site-vpn) | `vnets`, `aad_point_to_site_vpns` |
| Security and identity | [key-vault](examples/key-vault) | `key_vaults` |
| Security and identity | [app-registration](examples/app-registration) | `app_registrations` |
| Security and identity | [container-registry](examples/container-registry) | `container_registries` |
| Compute | [linux-virtual-machine](examples/linux-virtual-machine) | `vnets`, `key_vaults`, `linux_virtual_machines` |
| Compute | [windows-virtual-machine](examples/windows-virtual-machine) | `vnets`, `key_vaults`, `windows_virtual_machines` |
| Compute | [maintenance-configuration](examples/maintenance-configuration) | `maintenance_configurations` |
| App Service | [app-service-certificate-order](examples/app-service-certificate-order) | `app_service_certificates` |
| App Service | [linux-web-app](examples/linux-web-app) | `app_service_plans`, `web_apps`, `webapp_ssl_certificates` |
| App Service | [linux-function-app](examples/linux-function-app) | `app_service_plans`, `storage_accounts`, `function_apps` |
| App Service | [static-web-app](examples/static-web-app) | `static_web_apps` |
| App Service | [logic-app](examples/logic-app) | `logic_apps` |
| Data | [storage-account](examples/storage-account) | `storage_accounts` |
| Data | [postgresql-flexible-server](examples/postgresql-flexible-server) | `key_vaults`, `postgresql_flexible_servers` |
| Data | [mysql-flexible-server](examples/mysql-flexible-server) | `key_vaults`, `mysql_flexible_servers` |
| Data | [redis-cache](examples/redis-cache) | `redis_cache_servers` |
| Data | [managed-redis](examples/managed-redis) | `managed_redis_clusters` |
| Data | [event-hub-namespace](examples/event-hub-namespace) | `event_hub_namespaces` |
| Edge | [front-door](examples/front-door) | `front_doors`, `front_door_waf_policies`, `front_door_waf_common_custom_rules`, `front_door_waf_common_exclusions`, `front_door_waf_common_rule_group_overrides` |
| Monitoring | [log-analytics-workspace](examples/log-analytics-workspace) | `log_analytics_workspaces` |
| Monitoring | [application-insights](examples/application-insights) | `log_analytics_workspaces`, `application_insights` |
| Monitoring | [action-group](examples/action-group) | `action_groups` |
| Monitoring | [predefined-alerts](examples/predefined-alerts) | `log_analytics_workspaces`, `action_groups`, `predefined_alerts` |
| Monitoring | [azure-monitor-workspace](examples/azure-monitor-workspace) | `azure_monitor_workspaces` |
| Monitoring | [managed-grafana](examples/managed-grafana) | `log_analytics_workspaces`, `azure_monitor_workspaces`, `managed_grafana` |
| Communication | [communication-service](examples/communication-service) | `communication_services` |
| Communication | [email-communication-service](examples/email-communication-service) | `email_communication_services`, `communication_services` |

```sh
cd examples/<example>
terraform init
terraform plan -var-file=dev.tfvars
```
