variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "maintenance_configurations" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "maintenance_configuration" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  maintenance_configurations = var.maintenance_configurations
}
