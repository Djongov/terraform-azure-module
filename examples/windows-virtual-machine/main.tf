variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "vnets" {}
variable "key_vaults" {}
variable "windows_virtual_machines" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "windows_vm" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  vnets                    = var.vnets
  key_vaults               = var.key_vaults
  windows_virtual_machines = var.windows_virtual_machines
}
