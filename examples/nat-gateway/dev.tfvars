subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

# Each NAT gateway gets a static public IP. Attach subnets from var.vnets with their
# nat_gateway_key (see the virtual-network example), or existing subnets with subnet_ids.
nat_gateways = {
  egress = {
    idle_timeout_in_minutes = 4
    zones                   = ["1"] # at most one zone
    # subnet_ids = ["/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/virtualNetworks/<vnet>/subnets/<subnet>"]
  }
}
