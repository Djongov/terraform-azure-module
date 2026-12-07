locals {
  maintenance_configurations = var.maintenance_configurations != null ? var.maintenance_configurations : {}

  maintenance_configuration_ids = { for k, v in azurerm_maintenance_configuration.this : k => v.id }

  # VMs assigned to a maintenance configuration, keyed "<linux|windows>/<vm_key>"
  vm_maintenance_assignments = merge(
    {
      for k, v in local.linux_virtual_machines :
      "linux/${k}" => { configuration_key = v.maintenance_configuration_key, configuration_id = v.maintenance_configuration_id }
      if v.maintenance_configuration_key != null || v.maintenance_configuration_id != null
    },
    {
      for k, v in local.windows_virtual_machines :
      "windows/${k}" => { configuration_key = v.maintenance_configuration_key, configuration_id = v.maintenance_configuration_id }
      if v.maintenance_configuration_key != null || v.maintenance_configuration_id != null
    }
  )

  # Every VM of the module, keyed "<linux|windows>/<vm_key>"
  virtual_machines_by_os = merge(
    { for k, v in azurerm_linux_virtual_machine.this : "linux/${k}" => { id = v.id, location = v.location } },
    { for k, v in azurerm_windows_virtual_machine.this : "windows/${k}" => { id = v.id, location = v.location } }
  )
}

resource "azurerm_maintenance_configuration" "this" {
  for_each = local.maintenance_configurations

  name                     = each.value.name != null ? each.value.name : "${var.project_name}-${each.key}-mc-${var.environment}"
  resource_group_name      = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location                 = coalesce(each.value.location, azurerm_resource_group.this.location)
  scope                    = each.value.scope
  visibility               = each.value.visibility
  in_guest_user_patch_mode = each.value.scope == "InGuestPatch" ? "User" : null

  window {
    start_date_time      = each.value.start_date_time
    expiration_date_time = each.value.expiration_date_time
    duration             = each.value.duration
    time_zone            = each.value.time_zone
    recur_every          = each.value.recur_every
  }

  dynamic "install_patches" {
    for_each = each.value.scope == "InGuestPatch" && (each.value.linux != null || each.value.windows != null) ? [1] : []
    content {
      reboot = each.value.reboot

      dynamic "linux" {
        for_each = each.value.linux != null ? [each.value.linux] : []
        content {
          classifications_to_include    = linux.value.classifications_to_include
          package_names_mask_to_exclude = linux.value.package_names_mask_to_exclude
          package_names_mask_to_include = linux.value.package_names_mask_to_include
        }
      }

      dynamic "windows" {
        for_each = each.value.windows != null ? [each.value.windows] : []
        content {
          classifications_to_include = windows.value.classifications_to_include
          kb_numbers_to_exclude      = windows.value.kb_numbers_to_exclude
          kb_numbers_to_include      = windows.value.kb_numbers_to_include
        }
      }
    }
  }

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

# Assigns VMs to a maintenance configuration of this module (maintenance_configuration_key)
# or an existing one (maintenance_configuration_id)
resource "azurerm_maintenance_assignment_virtual_machine" "this" {
  for_each = local.vm_maintenance_assignments

  location                     = local.virtual_machines_by_os[each.key].location
  maintenance_configuration_id = each.value.configuration_key != null ? local.maintenance_configuration_ids[each.value.configuration_key] : each.value.configuration_id
  virtual_machine_id           = local.virtual_machines_by_os[each.key].id
}
