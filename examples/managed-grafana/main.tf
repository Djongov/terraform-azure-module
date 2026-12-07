variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "log_analytics_workspaces" {}
variable "azure_monitor_workspaces" {}
variable "managed_grafana" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "managed_grafana" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  log_analytics_workspaces = var.log_analytics_workspaces
  azure_monitor_workspaces = var.azure_monitor_workspaces
  managed_grafana          = var.managed_grafana
}
