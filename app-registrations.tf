locals {
  app_registrations = var.app_registrations != null ? var.app_registrations : {}

  app_registration_secrets = merge([
    for app_key, app in local.app_registrations : {
      for secret in toset(app.secrets) :
      "${app_key}/${secret}" => {
        app_key       = app_key
        secret        = secret
        rotation_days = app.secret_rotation_days
        expiry_hours  = "${app.secret_expiry_days * 24}h"
        key_vault_key = app.key_vault_key
        key_vault_id  = app.key_vault_id
      }
    }
  ]...)

  # Secrets stored in a key vault (filtered on caller-provided keys only)
  app_registration_secrets_stored = {
    for k, v in local.app_registration_secrets : k => v if v.key_vault_key != null || v.key_vault_id != null
  }

  # Additional owners, resolved to object IDs by iam.tf
  app_registration_owners = merge([
    for app_key, app in local.app_registrations : merge([
      for kind in ["users", "service_principals"] : {
        for principal in toset(try(app.owners[kind], null) != null ? app.owners[kind] : []) :
        "${app_key}/${kind}/${principal}" => {
          app_key   = app_key
          kind      = kind
          principal = principal
        }
      }
    ]...)
  ]...)

  # Stable generated IDs for app roles and permission scopes that do not set one
  app_registration_generated_ids = merge(
    merge([
      for app_key, app in local.app_registrations : {
        for value, role in coalesce(app.app_roles, {}) : "${app_key}/role/${value}" => true if role.id == null
      }
    ]...),
    merge([
      for app_key, app in local.app_registrations : {
        for value, scope in try(app.api.oauth2_permission_scopes, null) != null ? app.api.oauth2_permission_scopes : {} :
        "${app_key}/scope/${value}" => true if scope.id == null
      }
    ]...)
  )
}

resource "random_uuid" "app_registration" {
  for_each = local.app_registration_generated_ids
}

resource "azuread_application" "this" {
  for_each = local.app_registrations

  display_name     = each.value.display_name != null ? each.value.display_name : each.key
  description      = each.value.description
  sign_in_audience = each.value.sign_in_audience

  # The identity running Terraform stays an owner so it can keep managing the application
  owners = distinct(concat(
    [data.azurerm_client_config.current.object_id],
    [for k, o in local.app_registration_owners : local.principal_object_ids["${o.kind}/${o.principal}"] if o.app_key == each.key]
  ))

  template_id             = each.value.template_id
  identifier_uris         = each.value.identifier_uris
  group_membership_claims = each.value.group_membership_claims

  tags = [for k, v in merge(local.common_tags, coalesce(each.value.tags, {})) : "${k}:${v}"]

  dynamic "required_resource_access" {
    for_each = each.value.required_access
    content {
      resource_app_id = required_resource_access.value.resource_app_id

      dynamic "resource_access" {
        for_each = required_resource_access.value.resource_scopes
        content {
          id   = resource_access.value.id
          type = resource_access.value.type
        }
      }
    }
  }

  dynamic "api" {
    for_each = each.value.api != null ? [each.value.api] : []
    content {
      known_client_applications      = api.value.known_client_applications
      mapped_claims_enabled          = api.value.mapped_claims_enabled
      requested_access_token_version = api.value.requested_access_token_version

      dynamic "oauth2_permission_scope" {
        for_each = api.value.oauth2_permission_scopes
        content {
          id                         = oauth2_permission_scope.value.id != null ? oauth2_permission_scope.value.id : random_uuid.app_registration["${each.key}/scope/${oauth2_permission_scope.key}"].result
          value                      = oauth2_permission_scope.key
          admin_consent_description  = oauth2_permission_scope.value.admin_consent_description
          admin_consent_display_name = oauth2_permission_scope.value.admin_consent_display_name != null ? oauth2_permission_scope.value.admin_consent_display_name : oauth2_permission_scope.key
          user_consent_description   = oauth2_permission_scope.value.user_consent_description
          user_consent_display_name  = oauth2_permission_scope.value.user_consent_display_name
          enabled                    = oauth2_permission_scope.value.enabled
          type                       = oauth2_permission_scope.value.type
        }
      }
    }
  }

  dynamic "app_role" {
    for_each = each.value.app_roles
    content {
      id                   = app_role.value.id != null ? app_role.value.id : random_uuid.app_registration["${each.key}/role/${app_role.key}"].result
      value                = app_role.key
      allowed_member_types = app_role.value.allowed_member_types
      description          = app_role.value.description
      display_name         = app_role.value.display_name
      enabled              = app_role.value.enabled
    }
  }

  dynamic "optional_claims" {
    for_each = each.value.optional_claims != null ? [each.value.optional_claims] : []
    content {
      dynamic "id_token" {
        for_each = optional_claims.value.id_token
        content {
          name                  = id_token.value.name
          essential             = id_token.value.essential
          additional_properties = id_token.value.additional_properties
          source                = id_token.value.source
        }
      }

      dynamic "access_token" {
        for_each = optional_claims.value.access_token
        content {
          name                  = access_token.value.name
          essential             = access_token.value.essential
          additional_properties = access_token.value.additional_properties
          source                = access_token.value.source
        }
      }

      dynamic "saml2_token" {
        for_each = optional_claims.value.saml2_token
        content {
          name                  = saml2_token.value.name
          essential             = saml2_token.value.essential
          additional_properties = saml2_token.value.additional_properties
          source                = saml2_token.value.source
        }
      }
    }
  }

  dynamic "web" {
    for_each = each.value.web != null ? [each.value.web] : []
    content {
      redirect_uris = web.value.redirect_uris
      homepage_url  = web.value.home_page_url
      logout_url    = web.value.logout_url

      dynamic "implicit_grant" {
        for_each = web.value.implicit_grant != null ? [web.value.implicit_grant] : []
        content {
          access_token_issuance_enabled = implicit_grant.value.access_token_issuance_enabled
          id_token_issuance_enabled     = implicit_grant.value.id_token_issuance_enabled
        }
      }
    }
  }

  dynamic "single_page_application" {
    for_each = each.value.single_page_application != null ? [each.value.single_page_application] : []
    content {
      redirect_uris = single_page_application.value.redirect_uris
    }
  }

  dynamic "public_client" {
    for_each = each.value.public_client != null ? [each.value.public_client] : []
    content {
      redirect_uris = public_client.value.redirect_uris
    }
  }
}

resource "azuread_service_principal" "this" {
  for_each = local.app_registrations

  client_id                    = azuread_application.this[each.key].client_id
  app_role_assignment_required = each.value.app_role_assignment_required

  feature_tags {
    enterprise            = each.value.enterprise_application ? true : null
    custom_single_sign_on = each.value.custom_single_sign_on ? true : null
    gallery               = each.value.gallery_application ? true : null
    hide                  = each.value.hide ? true : null
  }
}

# One rotation clock per secret. Keep secret_rotation_days below secret_expiry_days:
# time_rotating only produces a diff once its rotation time has passed, so the gap
# between the two is the window in which an apply must run before the secret expires.
resource "time_rotating" "app_registration" {
  for_each = local.app_registration_secrets

  rotation_days = each.value.rotation_days
}

resource "azuread_application_password" "this" {
  for_each = local.app_registration_secrets

  application_id = azuread_application.this[each.value.app_key].id
  display_name   = each.value.secret
  start_date     = time_rotating.app_registration[each.key].id
  end_date       = timeadd(time_rotating.app_registration[each.key].id, each.value.expiry_hours)
}

resource "azurerm_key_vault_secret" "app_registration" {
  for_each = local.app_registration_secrets_stored

  name         = "${each.value.app_key}-${each.value.secret}-secret"
  value        = azuread_application_password.this[each.key].value
  content_type = "client-secret"
  key_vault_id = each.value.key_vault_key != null ? local.key_vault_ids[each.value.key_vault_key] : each.value.key_vault_id

  tags = local.common_tags

  # Data-plane writes and deletes need RBAC on the vault; keep the role
  # assignments alive until the secrets are gone on destroy.
  depends_on = [
    azurerm_role_assignment.key_vault,
    azurerm_role_assignment.key_vault_provider_access,
  ]
}
