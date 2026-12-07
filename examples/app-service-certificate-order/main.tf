variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "app_service_certificates" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "app_service_certificate" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  app_service_certificates = var.app_service_certificates
}
