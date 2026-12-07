variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "vnets" {}
variable "azure_firewalls" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "azure_firewall" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  vnets           = var.vnets
  azure_firewalls = var.azure_firewalls
}
