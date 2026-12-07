variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "log_analytics_workspaces" {}
variable "action_groups" {}
variable "predefined_alerts" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "predefined_alerts" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  log_analytics_workspaces = var.log_analytics_workspaces
  action_groups            = var.action_groups
  predefined_alerts        = var.predefined_alerts
}
