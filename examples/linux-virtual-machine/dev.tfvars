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

# The generated SSH private key is stored in a key vault: one created here
# (key_vault_key) or an existing one (key_vault_id)
key_vaults = {
  main = {
    network_default_action = "Allow" # lets Terraform write the secret from outside the vnet
    # Writing the secret needs a data-plane role on the vault for the identity running Terraform
    # iam = { users = { "<your-upn-or-object-id>" = ["Key Vault Secrets Officer"] } }
  }
}

linux_virtual_machines = {
  app = {
    admin_username          = "azureuser"
    size                    = "Standard_D2s_v3"
    subnet_key              = "main/vms" # or subnet_id = "<existing subnet id>"
    key_vault_key           = "main"     # or key_vault_id = "<existing key vault id>"
    generate_ssh_passphrase = true       # also stores a random passphrase next to the key

    public_ip_enabled             = true
    private_ip_address_allocation = "Static" # Dynamic or Static
    private_ip_address            = "10.0.1.10"

    os_disk_type                          = "Premium_LRS"
    os_disk_size_gb                       = 64
    os_disk_network_access_policy         = "DenyAll" # AllowAll, AllowPrivate (needs os_disk_access_id) or DenyAll
    os_disk_public_network_access_enabled = false

    source_image_reference = {
      publisher = "Canonical"
      offer     = "ubuntu-24_04-lts"
      sku       = "server"
    }

    identity = { type = "SystemAssigned" }

    nsg_rules = {
      ssh = {
        priority               = 100
        direction              = "Inbound"
        access                 = "Allow"
        protocol               = "Tcp"
        destination_port_range = "22"
        source_address_prefix  = "203.0.113.10/32"
      }
    }

    # Assign to an existing maintenance configuration (or maintenance_configuration_key
    # for one created with var.maintenance_configurations)
    # maintenance_configuration_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Maintenance/maintenanceConfigurations/<name>"

    tags = { role = "app" }
  }
}
