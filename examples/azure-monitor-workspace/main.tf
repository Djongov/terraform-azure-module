variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "azure_monitor_workspaces" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "azure_monitor_workspace" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  azure_monitor_workspaces = var.azure_monitor_workspaces
}
