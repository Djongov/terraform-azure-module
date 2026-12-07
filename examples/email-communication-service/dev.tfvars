subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

# Communication service to send the e-mails through
communication_services = {
  main = { data_location = "Europe" }
}

email_communication_services = {
  main = {
    data_location = "Europe"
    domains = {
      # Azure-managed domain (<guid>.azurecomm.net), verified automatically, so it can be linked straight away
      azure = {
        domain_management         = "AzureManaged"
        communication_service_key = "main"
        sender_usernames = {
          noreply = { display_name = "No Reply" }
        }
      }
      # Custom domain: add the DNS records from the email_communication_service_domain_verification
      # output, verify the domain, then set communication_service_key to link it
      custom = {
        name                             = "mail.example.com"
        domain_management                = "CustomerManaged"
        user_engagement_tracking_enabled = false
        # communication_service_key      = "main"
      }
    }
  }
}
