variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "app_service_plans" {}
variable "web_apps" {}
variable "webapp_ssl_certificates" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "linux_web_app" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  app_service_plans       = var.app_service_plans
  web_apps                = var.web_apps
  webapp_ssl_certificates = var.webapp_ssl_certificates
}
