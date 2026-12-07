variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "vnets" {}
variable "private_dns_resolvers" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "private_dns_resolver" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  vnets                 = var.vnets
  private_dns_resolvers = var.private_dns_resolvers
}
