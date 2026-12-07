variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "vnets" {}
variable "aad_point_to_site_vpns" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "aad_point_to_site_vpn" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  vnets                  = var.vnets
  aad_point_to_site_vpns = var.aad_point_to_site_vpns
}
