variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "managed_redis_clusters" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "managed_redis" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  managed_redis_clusters = var.managed_redis_clusters
}
