# Shared principal resolution for every `iam = { users, groups, service_principals }` input.
#
# Each entry is either an object ID (used as-is) or a name: a user principal name for
# users, a display name for groups and service principals. Names are looked up once
# here, however many resources reference them.
#
# To add an area: build a "<area>_role_assignments" map whose values carry
# `kind` ("users", "groups" or "service_principals") and `principal`, then add it to
# local.iam_role_assignment_sources below.

locals {
  iam_role_assignment_sources = [
    local.key_vault_role_assignments,
    local.log_analytics_role_assignments,
    local.windows_vm_role_assignments,
    local.managed_grafana_role_assignments,
    local.storage_account_role_assignments,
    local.container_registry_role_assignments,
    local.app_registration_owners, # owners only need principal resolution, no role
  ]

  iam_principals = distinct(flatten([
    for source in local.iam_role_assignment_sources : [
      for v in values(source) : { kind = v.kind, principal = v.principal }
    ]
  ]))

  iam_users_by_name  = toset([for p in local.iam_principals : p.principal if p.kind == "users" && !can(regex(local.guid_regex, p.principal))])
  iam_groups_by_name = toset([for p in local.iam_principals : p.principal if p.kind == "groups" && !can(regex(local.guid_regex, p.principal))])
  iam_spns_by_name   = toset([for p in local.iam_principals : p.principal if p.kind == "service_principals" && !can(regex(local.guid_regex, p.principal))])

  # "<kind>/<principal>" => object ID
  principal_object_ids = merge(
    { for p in local.iam_principals : "${p.kind}/${p.principal}" => p.principal if can(regex(local.guid_regex, p.principal)) },
    { for name, u in data.azuread_user.iam : "users/${name}" => u.object_id },
    { for name, g in data.azuread_group.iam : "groups/${name}" => g.object_id },
    { for name, s in data.azuread_service_principal.iam : "service_principals/${name}" => s.object_id },
  )
}

data "azuread_user" "iam" {
  for_each = local.iam_users_by_name

  user_principal_name = each.value
}

data "azuread_group" "iam" {
  for_each = local.iam_groups_by_name

  display_name     = each.value
  security_enabled = true
}

data "azuread_service_principal" "iam" {
  for_each = local.iam_spns_by_name

  display_name = each.value
}
