subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

key_vaults = {
  main = {
    sku_name                      = "standard" # standard or premium
    public_network_access_enabled = true
    network_bypass                = "AzureServices" # AzureServices or None
    network_default_action        = "Allow"         # Allow or Deny
    ip_rules                      = []
    soft_delete_retention_days    = 7
    purge_protection_enabled      = false
    # Allow subnets from var.vnets ("<vnet_key>/<subnet_key>") or existing subnets through the firewall.
    # The subnets need the Microsoft.KeyVault service endpoint.
    # subnet_keys = ["hub/app"]
    # subnet_ids  = ["/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/virtualNetworks/<vnet>/subnets/<subnet>"]

    # Grants Key Vault Secrets Officer to Microsoft first-party services: a client ID, display name or alias.
    # The service principal must exist in your tenant (it appears once the resource provider is registered).
    provider_access = [
      "Microsoft Azure App Service",
      # "Microsoft.Azure.CertificateRegistration", # App Service certificate orders
      # "Microsoft.AzureFrontDoor-Cdn",            # Front Door bring-your-own certificates
    ]
    # Random secrets generated and stored in the vault
    random_secrets = {
      api-key = { length = 32, special = false }
      jwt-signing-key = {
        length           = 64
        min_special      = 4
        override_special = "!#$%"
      }
    }
    # Role assignments. Keys are object IDs, or names (UPN for users, display name for groups and
    # service principals) which are looked up, so they must already exist.
    # iam = {
    #   users              = { "jane.doe@contoso.com" = ["Key Vault Administrator"] } # user principal name
    #   groups             = { "kv-readers" = ["Key Vault Secrets User"] }            # group display name
    #   service_principals = { "my-app" = ["Key Vault Secrets User"] }                # service principal display name
    # }
  }
}
