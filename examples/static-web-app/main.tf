variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "static_web_apps" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "static_web_app" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  static_web_apps = var.static_web_apps
}
