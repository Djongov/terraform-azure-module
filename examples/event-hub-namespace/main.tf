variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "event_hub_namespaces" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "event_hub" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  event_hub_namespaces = var.event_hub_namespaces
}
