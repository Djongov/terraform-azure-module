locals {
  common_tags = merge({
    "managed-by"                    = "terraform",
    "environment"                   = var.environment,
    "project"                       = var.project_name,
    "workspace"                     = terraform.workspace,
    "last-modified-in-terraform-by" = data.azurerm_client_config.current.object_id
    },
    var.repository_name != null ? { "repository" = var.repository_name } : {},
    var.common_tags
  )

  # Used where Azure limits name length
  project_short_name = coalesce(var.project_short_name, var.project_name)

  builtin_location_abbreviations = {
    # Europe
    "West Europe"          = "we"
    "westeurope"           = "we"
    "North Europe"         = "ne"
    "northeurope"          = "ne"
    "France Central"       = "fc"
    "francecentral"        = "fc"
    "France South"         = "fs"
    "francesouth"          = "fs"
    "Germany West Central" = "gwc"
    "germanywestcentral"   = "gwc"
    "Germany North"        = "gn"
    "germanynorth"         = "gn"
    "Norway East"          = "noe"
    "norwayeast"           = "noe"
    "Norway West"          = "now"
    "norwaywest"           = "now"
    "Sweden Central"       = "sec"
    "swedencentral"        = "sec"
    "Sweden South"         = "ses"
    "swedensouth"          = "ses"
    "Switzerland North"    = "sn"
    "switzerlandnorth"     = "sn"
    "Switzerland West"     = "sww"
    "switzerlandwest"      = "sww"
    "UK South"             = "uks"
    "uksouth"              = "uks"
    "UK West"              = "ukw"
    "ukwest"               = "ukw"
  }

  # Caller-supplied entries win, so a new region can be supported without a module change
  location_abbreviations = merge(local.builtin_location_abbreviations, var.location_abbreviations)

  # Strict lookup: var.location is validated against this map
  location_abbreviation = local.location_abbreviations[var.location]

  # Matches a GUID; used to tell object/client IDs apart from names
  guid_regex = "^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$"
}
