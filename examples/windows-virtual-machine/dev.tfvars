subscription_id = "1dc976fb-d7f9-4745-a365-93183a504b22"
environment     = "dev"
location        = "westeurope"
project_name    = "test"
common_tags = {
  "owner"       = "John Doe"
  "cost_center" = "IT"
}

# The VM's NIC goes into a subnet created here (subnet_key) or an existing one (subnet_id)
vnets = {
  main = {
    address_space = ["10.0.0.0/16"]
    subnets = {
      vms = { address_prefix = "10.0.1.0/24" }
    }
  }
}

# The generated administrator password is stored in a key vault: one created here
# (key_vault_key) or an existing one (key_vault_id)
key_vaults = {
  main = {
    network_default_action = "Allow" # lets Terraform write the secret from outside the vnet
    # Writing the secret needs a data-plane role on the vault for the identity running Terraform
    # iam = { users = { "<your-upn-or-object-id>" = ["Key Vault Secrets Officer"] } }
  }
}

windows_virtual_machines = {
  jump = {
    admin_username = "azureadmin"
    computer_name  = "jump01" # max 15 characters, defaults to the VM name
    size           = "Standard_D2s_v3"
    subnet_key     = "main/vms" # or subnet_id = "<existing subnet id>"
    key_vault_key  = "main"     # or key_vault_id = "<existing key vault id>"

    public_ip_enabled           = true
    public_ip_domain_name_label = "test-jump-dev-example"

    os_disk_type                          = "StandardSSD_LRS"
    os_disk_size_gb                       = 127
    os_disk_network_access_policy         = "DenyAll" # AllowAll, AllowPrivate (needs os_disk_access_id) or DenyAll
    os_disk_public_network_access_enabled = false

    source_image_reference = {
      publisher = "MicrosoftWindowsServer"
      offer     = "WindowsServer"
      sku       = "2022-Datacenter"
    }

    nsg_rules = {
      rdp = {
        priority               = 100
        direction              = "Inbound"
        access                 = "Allow"
        protocol               = "Tcp"
        destination_port_range = "3389"
        source_address_prefix  = "203.0.113.10/32"
      }
    }

    # Microsoft Entra ID login. Groups are object IDs or display names and must already exist.
    # entra_id_login = {
    #   administrators = ["<vm-admins-group>"] # Virtual Machine Administrator Login
    #   users          = ["<vm-users-group>"]  # Virtual Machine User Login
    # }

    # Assign to an existing maintenance configuration (or maintenance_configuration_key
    # for one created with var.maintenance_configurations)
    # maintenance_configuration_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Maintenance/maintenanceConfigurations/<name>"

    tags = { role = "jumphost" }
  }
}
