subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

communication_services = {
  main = {
    data_location = "Europe" # Where data is stored at rest, e.g. Europe, United States, UK
    # Store the primary connection string in an existing key vault (or key_vault_key for a vault of var.key_vaults)
    # key_vault_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.KeyVault/vaults/<vault>"
    tags = { tier = "messaging" }
  }
}
