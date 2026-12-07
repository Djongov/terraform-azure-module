variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "vnets" {}
variable "nat_gateways" {}
variable "private_dns_zones" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "virtual_network" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  vnets             = var.vnets
  nat_gateways      = var.nat_gateways
  private_dns_zones = var.private_dns_zones
}
