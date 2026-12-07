subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

# Azure creates a network watcher per region automatically (NetworkWatcher_<region> in NetworkWatcherRG).
# Declare one here only if you manage network watchers yourself; a subscription can have one per region.
network_watchers = {
  main = {}
}

# Subnet flow logs are configured on the subnet (var.vnets[*].subnets[*].flow_logs), e.g.:
# flow_logs = {
#   network_watcher_key         = "main"   # or network_watcher_name / network_watcher_resource_group_name for an existing one
#   storage_account_key         = "logs"   # or storage_account_id
#   log_analytics_workspace_key = "main"   # or log_analytics_workspace_id, enables traffic analytics
#   retention_policy_in_days    = 7
# }
