subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

private_dns_zones = {
  # Created by the module
  postgres = {
    name = "privatelink.postgres.database.azure.com"
    # Link vnets managed elsewhere (vnets of this module link themselves via var.vnets[*].private_dns_zone_links)
    # vnet_links = {
    #   shared = { virtual_network_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/virtualNetworks/<vnet>" }
    # }
  }
  # Referenced: a zone managed elsewhere, so other inputs can use it by key (private_dns_zone_key = "shared-blob")
  # shared-blob = { id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/privateDnsZones/privatelink.blob.core.windows.net" }
}
