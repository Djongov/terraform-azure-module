variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "key_vaults" {}
variable "mysql_flexible_servers" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "mysql" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  key_vaults             = var.key_vaults
  mysql_flexible_servers = var.mysql_flexible_servers
}
