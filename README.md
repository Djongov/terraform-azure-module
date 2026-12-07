# terraform-azure-module

This is a re-usable terraform module for deploying various Azure resources

## Terraform version

>= 1.11

## Providers

| Provider | Version |
| --- | --- |
| hashicorp/azurerm | = 5.16.0 |
| hashicorp/azuread | = 3.10.0 |
| hashicorp/random | = 3.9.1 |
| hashicorp/time | = 0.14.2 |

## Examples

Each folder deploys one resource type (plus the module's resource group). `main.tf` only wires variables into the module; all values live in `dev.tfvars`, where optional features that need existing resources are shown commented out.

| Example | Module input |
| --- | --- |
| [resource-group](examples/resource-group) | (always created) |
| [storage-account](examples/storage-account) | `storage_accounts` |
| [key-vault](examples/key-vault) | `key_vaults` |
| [static-web-app](examples/static-web-app) | `static_web_apps` |
| [postgresql-flexible-server](examples/postgresql-flexible-server) | `postgresql_flexible_servers` (with a key vault for the admin password) |
| [app-service-certificate-order](examples/app-service-certificate-order) | `app_service_certificates` (billed on apply) |
| [linux-web-app](examples/linux-web-app) | `app_service_plans`, `web_apps`, `webapp_ssl_certificates` |

```sh
cd examples/<example>
terraform init
terraform plan -var-file=dev.tfvars
```
