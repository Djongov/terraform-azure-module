subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

container_registries = {
  main = {
    sku                      = "Premium" # Basic, Standard or Premium (Premium needed for encryption, georeplication, retention)
    admin_enabled            = false
    zone_redundancy_enabled  = false
    retention_policy_in_days = 7 # Untagged manifest retention, Premium only
    georeplications = [
      { location = "northeurope", zone_redundancy_enabled = false, global_endpoint_routing_enabled = false }
    ]
    identity = { type = "SystemAssigned" } # A user-assigned identity is added automatically when encryption is set

    # GitHub Actions OIDC push identity: subject repo:<organization>/<repository>:ref:refs/heads/<branch>
    github_oidc = {
      app = {
        organization = "<github-organization>"
        repository   = "<repository>"
        branch       = "main"
        # environment = "production" # Use a GitHub environment instead of a branch
        roles = ["AcrPush"]
      }
    }

    # Customer-managed key encryption, needs an existing key vault with purge protection
    # encryption = {
    #   key_vault_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.KeyVault/vaults/<vault>" # The module creates the key and grants access
    #   # key_vault_key_id = "https://<vault>.vault.azure.net/keys/<key>" # Or use an existing key
    # }

    # Role assignments on the registry; keys are object IDs or names (UPN / display name)
    # iam = {
    #   groups = { "<group-object-id>" = ["AcrPull"] }
    # }

    # Diagnostic settings, need an existing destination
    # diagnostic_settings = {
    #   law = {
    #     log_analytics_workspace_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.OperationalInsights/workspaces/<workspace>"
    #     log_categories             = { Audit = true, AllMetrics = true }
    #   }
    # }
    tags = { tier = "build" }
  }
}
