variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "log_analytics_workspaces" {}
variable "application_insights" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "application_insights" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  log_analytics_workspaces = var.log_analytics_workspaces
  application_insights     = var.application_insights
}
