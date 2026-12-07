subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

# Hard dependency: the resource_deleted alert queries the AzureActivity table. Export the
# subscription activity log to this workspace separately (not done by this module).
log_analytics_workspaces = {
  main = {
    retention_in_days = 30
  }
}

# Hard dependency: every predefined alert needs at least one action group
action_groups = {
  ops = {
    email_recipients = [
      { name = "on-call", email_address = "oncall@example.com" }
    ]
  }
}

# Subscription-wide alerts. Enable them from one deployment per subscription.
predefined_alerts = {
  service_health = {
    action_group_keys      = ["ops"]                   # Keys of action_groups
    service_health_regions = ["West Europe", "Global"] # Region display names; omit for all regions
    # action_group_ids = ["<existing-action-group-id>"] # Existing action groups
  }
  resource_health = {
    action_group_keys = ["ops"]
  }
  role_assignment_changed = {
    action_group_keys = ["ops"]
  }
  resource_deleted = {
    action_group_keys           = ["ops"]
    log_analytics_workspace_key = "main" # Or log_analytics_workspace_id = "<existing-workspace-id>"
    severity                    = 3      # 0 critical .. 4 verbose
    # Callers to ignore (UPN for users, object ID for service principals), e.g. the Terraform identity
    # excluded_callers = ["<terraform-service-principal-object-id>"]
  }
  # A second alert of the same type, e.g. production regions to another team
  # service_health_prod = {
  #   type              = "service_health"
  #   action_group_ids  = ["<existing-action-group-id>"]
  # }
}
