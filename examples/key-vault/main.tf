variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "key_vaults" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "key_vault" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  key_vaults = var.key_vaults
}
