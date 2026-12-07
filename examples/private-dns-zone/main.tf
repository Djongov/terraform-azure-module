variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "private_dns_zones" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "private_dns_zone" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  private_dns_zones = var.private_dns_zones
}
