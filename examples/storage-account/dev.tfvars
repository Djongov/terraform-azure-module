subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

storage_accounts = {
  data = {
    account_tier             = "Standard"  # Standard or Premium
    account_kind             = "StorageV2" # BlobStorage, BlockBlobStorage, FileStorage, Storage, StorageV2
    account_replication_type = "LRS"       # LRS, GRS, RAGRS, ZRS, GZRS, RAGZRS
    access_tier              = "Hot"       # Hot, Cool, Cold, Premium
    containers = {
      uploads = { access_type = "private", metadata = { purpose = "uploads" } }
    }
    file_shares = {
      shared = { quota = 10 }
    }
    queues = {
      jobs = {}
    }
    tables = {
      audit = {}
    }
    # Optional private endpoint, needs an existing subnet and private DNS zone
    # private_endpoint = {
    #   endpoint_type        = "blob"
    #   subnet_id            = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/virtualNetworks/<vnet>/subnets/<subnet>"
    #   private_dns_zone_ids = ["/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/privateDnsZones/privatelink.blob.core.windows.net"]
    # }
    tags = { tier = "data" }
  }
}
