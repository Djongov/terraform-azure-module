# Purchased App Service certificates
resource "azurerm_app_service_certificate_order" "this" {
  for_each = var.app_service_certificates != null ? var.app_service_certificates : {}

  name                = coalesce(each.value.name, each.key)
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location            = "global"
  distinguished_name  = each.value.dns_name
  product_type        = each.value.product_type
  auto_renew          = each.value.auto_renew
  key_size            = each.value.key_size
  validity_in_years   = each.value.validity_in_years

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))

  lifecycle {
    # Azure reports the remaining validity after renewals
    ignore_changes = [validity_in_years]
  }
}
