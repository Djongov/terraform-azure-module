subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

# Hard dependency: workspace-based Application Insights stores its data in Log Analytics
log_analytics_workspaces = {
  main = {
    retention_in_days = 30
  }
}

application_insights = {
  api = {
    application_type            = "web"  # web, java, Node.JS, MobileCenter, ios, other, phone, store
    log_analytics_workspace_key = "main" # Key of log_analytics_workspaces
    # log_analytics_workspace_id = "<existing-log-analytics-workspace-id>" # Instead of log_analytics_workspace_key
    retention_in_days                    = 90 # 30, 60, 90, 120, 180, 270, 365, 550 or 730
    daily_data_cap_in_gb                 = 5  # Defaults to 100
    daily_data_cap_notifications_enabled = true
    sampling_percentage                  = 100 # Percentage of telemetry kept
    ip_masking_enabled                   = true
    local_authentication_enabled         = false # Require Entra ID authentication for ingestion
    # name               = "custom-appinsights-name" # Overrides default naming
    # resource_group_name = "<other-resource-group>"
    tags = {
      "component" = "api"
    }
  }
}
