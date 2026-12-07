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
    # Grants Key Vault Secrets Officer to these Microsoft first-party services
    provider_access = [
      "Microsoft.Azure.CertificateRegistration",
      "Microsoft Azure WebSites",
      "Microsoft.AzureFrontDoor-Cdn",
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
    # Role assignments. Principals are looked up by name, so they must already exist.
    # iam = {
    #   users              = { "jane.doe@contoso.com" = ["Key Vault Administrator"] } # user principal name
    #   groups             = { "kv-readers" = ["Key Vault Secrets User"] }            # group display name
    #   service_principals = { "my-app" = ["Key Vault Secrets User"] }                # service principal display name
    # }
  }
}
