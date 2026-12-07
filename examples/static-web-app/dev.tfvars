subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

static_web_apps = {
  frontend = {
    sku                                = "Standard" # Free or Standard
    configuration_file_changes_enabled = true
    preview_environments_enabled       = true
    public_network_access_enabled      = true
    identity                           = { type = "SystemAssigned" } # Standard SKU only
    # Custom domains need a DNS record you control before validation completes
    # custom_domains = [
    #   { domain_name = "www.example.com", validation_type = "dns-txt-token" }, # cname-delegation or dns-txt-token
    # ]
  }
}
