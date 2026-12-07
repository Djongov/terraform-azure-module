variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "communication_services" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "communication_service" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  communication_services = var.communication_services
}
