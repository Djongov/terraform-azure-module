subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

log_analytics_workspaces = {
  main = {
    sku               = "PerGB2018"
    retention_in_days = 30
    daily_quota_gb    = 1     # -1 for unlimited
    sentinel_enabled  = false # onboards the workspace to Microsoft Sentinel (billed)
    # internet_ingestion_access_type = "Enabled"
    # internet_query_access_type     = "Enabled"

    # Role assignments. Keys are object IDs, or names (UPN for users, display name for groups and
    # service principals) which are looked up, so they must already exist.
    # iam = {
    #   users  = { "jane.doe@contoso.com" = ["Log Analytics Reader"] }
    #   groups = { "ops" = ["Log Analytics Contributor"] }
    # }
  }
}
