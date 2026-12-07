locals {
  windows_virtual_machines = var.windows_virtual_machines != null ? var.windows_virtual_machines : {}

  # The computer name defaults to the VM name and Windows limits it to 15 characters
  windows_vm_names = {
    for k, v in local.windows_virtual_machines :
    k => v.name != null ? v.name : substr("${var.project_name}-${k}-vm-${var.environment}", 0, 15)
  }

  # Key vault secret names only allow alphanumerics and dashes
  windows_vm_secret_prefixes = {
    for k, name in local.windows_vm_names : k => replace(name, "/[^0-9A-Za-z-]/", "-")
  }

  windows_vms_with_public_ip   = { for k, v in local.windows_virtual_machines : k => v if v.public_ip_enabled }
  windows_vms_with_nsg         = { for k, v in local.windows_virtual_machines : k => v if v.nsg_rules != null }
  windows_vms_with_entra_login = { for k, v in local.windows_virtual_machines : k => v if v.entra_id_login != null }

  windows_vm_nsg_rules = merge([
    for vm_key, vm in local.windows_vms_with_nsg : {
      for rule_key, rule in vm.nsg_rules :
      "${vm_key}/${rule_key}" => merge(rule, {
        vm_key   = vm_key
        rule_key = rule_key
      })
    }
  ]...)

  # Entra ID login groups, resolved by iam.tf
  windows_vm_role_assignments = merge([
    for vm_key, vm in local.windows_vms_with_entra_login : merge(
      {
        for group in toset(vm.entra_id_login.administrators) :
        "${vm_key}/groups/${group}/Virtual Machine Administrator Login" => {
          vm_key    = vm_key
          kind      = "groups"
          principal = group
          role      = "Virtual Machine Administrator Login"
        }
      },
      {
        for group in toset(vm.entra_id_login.users) :
        "${vm_key}/groups/${group}/Virtual Machine User Login" => {
          vm_key    = vm_key
          kind      = "groups"
          principal = group
          role      = "Virtual Machine User Login"
        }
      }
    )
  ]...)
}

# Tracks each VM's resolved name. A name change redeploys the VM and, through
# replace_triggered_by below, also rotates the administrator password, so the key
# vault secret is recreated under the new name with a new value.
resource "terraform_data" "windows_vm_identity" {
  for_each = local.windows_virtual_machines

  triggers_replace = local.windows_vm_names[each.key]
}

resource "random_password" "windows_vm" {
  for_each = local.windows_virtual_machines

  length           = 20
  lower            = true
  upper            = true
  numeric          = true
  special          = true
  override_special = "!#$%"

  lifecycle {
    replace_triggered_by = [terraform_data.windows_vm_identity[each.key]]
  }
}

resource "azurerm_public_ip" "windows_vm" {
  for_each = local.windows_vms_with_public_ip

  name                = "${local.windows_vm_names[each.key]}-pip"
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location            = coalesce(each.value.location, azurerm_resource_group.this.location)
  allocation_method   = "Static"
  domain_name_label   = each.value.public_ip_domain_name_label

  tags = merge(
    local.common_tags,
    { "vm_name" = local.windows_vm_names[each.key] }
  )
}

resource "azurerm_network_interface" "windows_vm" {
  for_each = local.windows_virtual_machines

  name                = "${local.windows_vm_names[each.key]}-nic"
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location            = coalesce(each.value.location, azurerm_resource_group.this.location)

  ip_configuration {
    name                          = "internal"
    subnet_id                     = each.value.subnet_key != null ? local.subnet_ids[each.value.subnet_key] : each.value.subnet_id
    private_ip_address_allocation = each.value.private_ip_address_allocation
    private_ip_address            = each.value.private_ip_address
    public_ip_address_id          = each.value.public_ip_enabled ? azurerm_public_ip.windows_vm[each.key].id : null
  }

  tags = merge(
    local.common_tags,
    { "vm_name" = local.windows_vm_names[each.key] }
  )
}

resource "azurerm_windows_virtual_machine" "this" {
  for_each = local.windows_virtual_machines

  name                  = local.windows_vm_names[each.key]
  computer_name         = each.value.computer_name
  resource_group_name   = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location              = coalesce(each.value.location, azurerm_resource_group.this.location)
  size                  = each.value.size
  admin_username        = each.value.admin_username
  admin_password        = random_password.windows_vm[each.key].result
  network_interface_ids = [azurerm_network_interface.windows_vm[each.key].id]

  # Platform-orchestrated patching; required for maintenance configuration assignments
  patch_assessment_mode                                  = "AutomaticByPlatform"
  patch_mode                                             = "AutomaticByPlatform"
  bypass_platform_safety_checks_on_user_schedule_enabled = true

  os_disk {
    name                 = "${local.windows_vm_names[each.key]}-osdisk"
    caching              = "ReadWrite"
    storage_account_type = each.value.os_disk_type
    disk_size_gb         = each.value.os_disk_size_gb
  }

  source_image_reference {
    publisher = each.value.source_image_reference.publisher
    offer     = each.value.source_image_reference.offer
    sku       = each.value.source_image_reference.sku
    version   = each.value.source_image_reference.version
  }

  identity {
    type         = each.value.identity.type
    identity_ids = each.value.identity.identity_ids
  }

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

# OS disk export controls.
#
# The VM resource creates its OS disk inline, and azurerm's os_disk block exposes
# neither networkAccessPolicy nor publicNetworkAccess. Creating the disk as a
# standalone azurerm_managed_disk and attaching it with os_managed_disk_id is not an
# alternative: an attached OS disk cannot be combined with osProfile, so
# admin_username, admin_password, computer_name and the patch settings above would
# be dropped. The VM therefore keeps creating the disk and the two properties are
# patched onto it afterwards.
resource "azapi_update_resource" "windows_vm_os_disk_network_access" {
  for_each = local.windows_virtual_machines

  type        = "Microsoft.Compute/disks@2024-03-02"
  resource_id = azurerm_windows_virtual_machine.this[each.key].os_disk[0].id

  body = {
    properties = merge(
      {
        networkAccessPolicy = each.value.os_disk_network_access_policy
        publicNetworkAccess = each.value.os_disk_public_network_access_enabled ? "Enabled" : "Disabled"
      },
      each.value.os_disk_access_id != null ? { diskAccessId = each.value.os_disk_access_id } : {}
    )
  }
}

resource "azurerm_key_vault_secret" "windows_vm_password" {
  for_each = local.windows_virtual_machines

  # The secret name follows the VM name: a rename redeploys the VM with a rotated
  # password (see terraform_data.windows_vm_identity), so the secret is recreated too.
  name         = "${local.windows_vm_secret_prefixes[each.key]}-password"
  value        = random_password.windows_vm[each.key].result
  key_vault_id = each.value.key_vault_key != null ? local.key_vault_ids[each.value.key_vault_key] : each.value.key_vault_id

  tags = merge(
    local.common_tags,
    { "vm_name" = local.windows_vm_names[each.key] }
  )

  # Data-plane writes and deletes need RBAC on the vault; keep the role
  # assignments alive until the secrets are gone on destroy.
  depends_on = [
    azurerm_role_assignment.key_vault,
    azurerm_role_assignment.key_vault_provider_access,
  ]
}

# Microsoft Entra ID login
resource "azurerm_virtual_machine_extension" "windows_vm_entra_id_login" {
  for_each = local.windows_vms_with_entra_login

  name                       = "AADLogin"
  virtual_machine_id         = azurerm_windows_virtual_machine.this[each.key].id
  publisher                  = "Microsoft.Azure.ActiveDirectory"
  type                       = "AADLoginForWindows"
  type_handler_version       = "2.2"
  auto_upgrade_minor_version = true

  settings = each.value.entra_id_login.allowed_aad_groups != null ? jsonencode({
    allowedAadGroups = each.value.entra_id_login.allowed_aad_groups
    mdmId            = data.azurerm_client_config.current.tenant_id
  }) : null

  tags = local.common_tags
}

resource "azurerm_role_assignment" "windows_vm" {
  for_each = local.windows_vm_role_assignments

  scope                = azurerm_windows_virtual_machine.this[each.value.vm_key].id
  role_definition_name = each.value.role
  principal_id         = local.principal_object_ids["${each.value.kind}/${each.value.principal}"]

  depends_on = [azurerm_virtual_machine_extension.windows_vm_entra_id_login]
}

resource "azurerm_network_security_group" "windows_vm" {
  for_each = local.windows_vms_with_nsg

  name                = "${local.windows_vm_names[each.key]}-nsg"
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location            = coalesce(each.value.location, azurerm_resource_group.this.location)

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_network_interface_security_group_association" "windows_vm" {
  for_each = local.windows_vms_with_nsg

  network_interface_id      = azurerm_network_interface.windows_vm[each.key].id
  network_security_group_id = azurerm_network_security_group.windows_vm[each.key].id
}

resource "azurerm_network_security_rule" "windows_vm" {
  for_each = local.windows_vm_nsg_rules

  name      = coalesce(each.value.name, each.value.rule_key)
  priority  = each.value.priority
  direction = each.value.direction
  access    = each.value.access
  protocol  = each.value.protocol

  source_port_range            = each.value.source_port_range
  destination_port_range       = each.value.destination_port_range
  source_address_prefix        = each.value.source_address_prefixes == null ? coalesce(each.value.source_address_prefix, "*") : null
  source_address_prefixes      = each.value.source_address_prefixes
  destination_address_prefix   = each.value.destination_address_prefixes == null ? coalesce(each.value.destination_address_prefix, "*") : null
  destination_address_prefixes = each.value.destination_address_prefixes
  description                  = coalesce(each.value.description, "${each.value.vm_key} - ${each.value.rule_key} rule for ${local.project_short_name} in ${var.environment} environment")

  network_security_group_name = azurerm_network_security_group.windows_vm[each.value.vm_key].name
  resource_group_name         = azurerm_network_security_group.windows_vm[each.value.vm_key].resource_group_name
}
