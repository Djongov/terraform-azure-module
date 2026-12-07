subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

maintenance_configurations = {
  weekly = {
    scope           = "InGuestPatch" # Extension, Host, InGuestPatch, OSImage, SQLDB, SQLManagedInstance
    start_date_time = "2030-01-04 22:00"
    duration        = "03:55" # hh:mm
    time_zone       = "W. Europe Standard Time"
    recur_every     = "Week Saturday"
    reboot          = "IfRequired" # Never, Always, IfRequired

    linux = {
      classifications_to_include = ["Critical", "Security"] # Critical, Security, Other
    }
    windows = {
      classifications_to_include = ["Critical", "Security", "UpdateRollup"]
      kb_numbers_to_exclude      = ["KB0000000"]
    }

    tags = { patching = "weekly" }
  }
}
