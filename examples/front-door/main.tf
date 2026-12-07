variable "subscription_id" {}
variable "environment" {}
variable "location" {}
variable "project_name" {}
variable "common_tags" {}
variable "front_doors" {}
variable "front_door_waf_policies" {}
variable "front_door_waf_common_custom_rules" {}
variable "front_door_waf_common_exclusions" {}
variable "front_door_waf_common_rule_group_overrides" {}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

module "front_door" {
  source = "../../"

  subscription_id = var.subscription_id
  environment     = var.environment
  location        = var.location
  project_name    = var.project_name
  common_tags     = var.common_tags

  front_doors                                = var.front_doors
  front_door_waf_policies                    = var.front_door_waf_policies
  front_door_waf_common_custom_rules         = var.front_door_waf_common_custom_rules
  front_door_waf_common_exclusions           = var.front_door_waf_common_exclusions
  front_door_waf_common_rule_group_overrides = var.front_door_waf_common_rule_group_overrides
}
