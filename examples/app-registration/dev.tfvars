subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

app_registrations = {
  api = {
    display_name                 = "Example API"
    sign_in_audience             = "AzureADMyOrg"
    app_role_assignment_required = false
    group_membership_claims      = ["SecurityGroup"]
    # identifier_uris need a verified domain or the api://<client-id> form, so they are set after the first apply
    # identifier_uris = ["api://<client-id>"]

    # Client secrets, rotated every secret_rotation_days and valid for secret_expiry_days
    secrets              = ["backend"]
    secret_rotation_days = 165
    secret_expiry_days   = 180
    # Store the secrets in an existing key vault (or use key_vault_key for a vault of var.key_vaults)
    # key_vault_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.KeyVault/vaults/<vault>"

    # Additional owners (the identity running Terraform is always an owner); object IDs or UPNs
    # owners = {
    #   users = ["<user-object-id-or-upn>"]
    # }

    api = {
      requested_access_token_version = 2
      oauth2_permission_scopes = {
        access_as_user = {
          admin_consent_description = "Access the API as the signed-in user"
          user_consent_description  = "Access the API on your behalf"
          type                      = "User"
        }
      }
    }

    app_roles = {
      "Data.Read" = {
        allowed_member_types = ["Application"]
        description          = "Read data"
        display_name         = "Data reader"
      }
    }

    required_access = [
      {
        resource_app_id = "00000003-0000-0000-c000-000000000000" # Microsoft Graph
        resource_scopes = [
          { id = "e1fe6dd8-ba31-4d61-89e7-88639da4683d", type = "Scope" } # User.Read
        ]
      }
    ]

    optional_claims = {
      access_token = [{ name = "groups" }]
    }
  }

  web = {
    enterprise_application = true
    web = {
      redirect_uris  = ["https://localhost:5001/signin-oidc"]
      home_page_url  = "https://localhost:5001"
      implicit_grant = { id_token_issuance_enabled = true }
    }
  }
}
