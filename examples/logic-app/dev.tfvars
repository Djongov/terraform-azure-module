subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

logic_apps = {
  nightly = {
    enabled  = true
    identity = { type = "SystemAssigned" }

    recurrence_trigger = {
      name             = "every-night"
      frequency        = "Day" # Month, Week, Day, Hour, Minute or Second
      interval         = 1
      time_zone        = "W. Europe Standard Time"
      at_these_hours   = [2]
      at_these_minutes = [0]
    }

    # Triggers and actions from an exported workflow definition (path relative to the working directory)
    # file = "./workflows/nightly.json"

    # Existing API connections bound to the workflow's $connections parameter
    # api_connections = {
    #   office365 = {}                                   # connection "office365" to the "office365" managed API
    #   office365-2 = { managed_api = "office365" }      # a second connection to the same API
    #   azuremonitorlogs = {
    #     connection_properties = { authentication = { type = "ManagedServiceIdentity" } }
    #   }
    # }

    tags = { tier = "automation" }
  }
}
