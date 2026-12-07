subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

azure_monitor_workspaces = {
  prometheus = {
    public_network_access_enabled = true
    # name                = "custom-amw-name" # Overrides default naming
    # resource_group_name = "<other-resource-group>"
    tags = {
      "component" = "metrics"
    }
  }
}
