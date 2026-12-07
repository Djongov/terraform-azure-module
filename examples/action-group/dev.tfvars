subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

action_groups = {
  ops = {
    short_name = "ops-alerts" # Max 12 characters, shown in notifications
    email_recipients = [
      {
        name                    = "on-call"
        email_address           = "oncall@example.com"
        use_common_alert_schema = true
      }
    ]
    # sms_recipients = [
    #   { name = "on-call-sms", country_code = "1", phone_number = "<phone-number>" }
    # ]
    # webhook_receivers = [
    #   { name = "chat", service_uri = "<webhook-url>", use_common_alert_schema = true }
    # ]
    arm_role_receivers = [
      {
        name    = "subscription-owners"
        role_id = "8e3af657-a8ff-443c-a75c-2fe8c4bcb635" # Built-in Owner role
      }
    ]
  }
}
