subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

# Buys an App Service certificate: billed on apply
app_service_certificates = {
  example-com = {
    dns_name          = "CN=example.com"
    product_type      = "Standard" # Standard or WildCard
    auto_renew        = true
    key_size          = 2048
    validity_in_years = 1 # 1 or 3, ignored after creation
    # name = "example-com-cert" # defaults to the map key
    tags = { domain = "example.com" }
  }
}
