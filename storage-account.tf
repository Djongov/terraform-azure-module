locals {
  storage_accounts = var.storage_accounts != null ? var.storage_accounts : {}

  storage_account_names = {
    # Storage account names: 3-24 characters, lowercase letters and numbers only
    for k, v in local.storage_accounts :
    k => v.name != null ? v.name : lower(substr(replace("${local.project_short_name}${k}${var.environment}", "/[^a-zA-Z0-9]/", ""), 0, 24))
  }

  flattened_containers = flatten([
    for k, v in local.storage_accounts : [
      for container_key, container_value in coalesce(v.containers, {}) : {
        storage_account = k
        name            = container_key
        access_type     = container_value.access_type
        metadata        = coalesce(container_value.metadata, {})
      }
    ]
  ])

  flattened_file_shares = flatten([
    for k, v in local.storage_accounts : [
      for file_share_key, file_share_value in coalesce(v.file_shares, {}) : {
        storage_account = k
        name            = file_share_key
        metadata        = coalesce(file_share_value.metadata, {})
        quota           = file_share_value.quota
      }
    ]
  ])

  flattened_queues = flatten([
    for k, v in local.storage_accounts : [
      for queue_key, queue_value in coalesce(v.queues, {}) : {
        storage_account = k
        name            = queue_key
        metadata        = coalesce(queue_value.metadata, {})
      }
    ]
  ])

  flattened_tables = flatten([
    for k, v in local.storage_accounts : [
      for table_key, table_value in coalesce(v.tables, {}) : {
        storage_account = k
        name            = table_key
      }
    ]
  ])

  # Private endpoints. The single `private_endpoint` object keeps the key of its
  # storage account; entries of `private_endpoints` are keyed "<account>/<endpoint>".
  storage_private_endpoints = merge(
    {
      for k, v in local.storage_accounts : k => merge(v.private_endpoint, {
        storage_account = k
        endpoint_key    = v.private_endpoint.endpoint_type
        subresource     = v.private_endpoint.endpoint_type
      }) if v.private_endpoint != null
    },
    merge([
      for k, v in local.storage_accounts : {
        for pe_key, pe in coalesce(v.private_endpoints, {}) :
        "${k}/${pe_key}" => merge(pe, {
          storage_account = k
          endpoint_key    = pe_key
          subresource     = coalesce(pe.endpoint_type, pe_key)
        })
      }
    ]...)
  )

  storage_account_role_assignments = merge([
    for sa_key, sa in local.storage_accounts : merge([
      for kind in ["users", "groups", "service_principals"] : merge([
        for principal, roles in coalesce(try(sa.iam[kind], null), {}) : {
          for role in toset(roles) :
          "${sa_key}/${kind}/${principal}/${role}" => {
            sa_key    = sa_key
            kind      = kind
            principal = principal
            role      = role
          }
        }
      ]...)
    ]...)
  ]...)
}

resource "azurerm_storage_account" "this" {
  for_each = local.storage_accounts

  name                = local.storage_account_names[each.key]
  resource_group_name = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  location            = coalesce(each.value.location, azurerm_resource_group.this.location)
  # Provider default is StorageV2. Changing Storage (v1) to StorageV2 upgrades in place
  account_kind             = each.value.account_kind
  account_tier             = each.value.account_tier
  account_replication_type = each.value.account_replication_type
  # Access tiers do not apply to legacy general-purpose v1 ("Storage") accounts
  access_tier                      = each.value.account_kind != "Storage" ? each.value.access_tier : null
  allow_nested_items_to_be_public  = each.value.allow_nested_items_to_be_public
  cross_tenant_replication_enabled = each.value.cross_tenant_replication_enabled
  shared_access_key_enabled        = each.value.shared_access_key_enabled

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_storage_container" "this" {
  for_each = {
    for container in local.flattened_containers :
    "${container.storage_account}-${container.name}" => container
  }

  name                  = each.value.name
  storage_account_id    = azurerm_storage_account.this[each.value.storage_account].id
  container_access_type = each.value.access_type
  metadata              = each.value.metadata
}

resource "azurerm_storage_share" "this" {
  for_each = {
    for share in local.flattened_file_shares :
    "${share.storage_account}-${share.name}" => share
  }

  name               = each.value.name
  storage_account_id = azurerm_storage_account.this[each.value.storage_account].id
  metadata           = each.value.metadata
  quota              = each.value.quota

  lifecycle {
    ignore_changes = [metadata]
  }
}

resource "azurerm_storage_queue" "this" {
  for_each = {
    for queue in local.flattened_queues :
    "${queue.storage_account}-${queue.name}" => queue
  }

  name               = each.value.name
  storage_account_id = azurerm_storage_account.this[each.value.storage_account].id
  metadata           = each.value.metadata
}

resource "azurerm_storage_table" "this" {
  for_each = {
    for table in local.flattened_tables :
    "${table.storage_account}-${table.name}" => table
  }

  name               = each.value.name
  storage_account_id = azurerm_storage_account.this[each.value.storage_account].id
}

resource "azurerm_private_endpoint" "storage" {
  for_each = local.storage_private_endpoints

  name                          = each.value.name != null ? each.value.name : lower("${local.storage_account_names[each.value.storage_account]}-${each.value.endpoint_key}-pe")
  location                      = coalesce(each.value.location, azurerm_storage_account.this[each.value.storage_account].location)
  resource_group_name           = coalesce(each.value.resource_group_name, azurerm_storage_account.this[each.value.storage_account].resource_group_name)
  subnet_id                     = each.value.subnet_key != null ? local.subnet_ids[each.value.subnet_key] : each.value.subnet_id
  custom_network_interface_name = each.value.custom_network_interface_name != null ? each.value.custom_network_interface_name : lower("${local.storage_account_names[each.value.storage_account]}-${each.value.endpoint_key}-pe-nic")

  private_service_connection {
    name                           = lower("${local.storage_account_names[each.value.storage_account]}-${each.value.endpoint_key}-psc")
    private_connection_resource_id = azurerm_storage_account.this[each.value.storage_account].id
    is_manual_connection           = false
    subresource_names              = [each.value.subresource]
  }

  dynamic "private_dns_zone_group" {
    for_each = (
      each.value.private_dns_zone_key != null ||
      each.value.private_dns_zone_id != null ||
      length(coalesce(each.value.private_dns_zone_ids, [])) > 0
    ) ? [1] : []

    content {
      name = "default"
      private_dns_zone_ids = distinct(concat(
        coalesce(each.value.private_dns_zone_ids, []),
        each.value.private_dns_zone_id != null ? [each.value.private_dns_zone_id] : [],
        each.value.private_dns_zone_key != null ? [local.private_dns_zone_ids[each.value.private_dns_zone_key]] : [],
      ))
    }
  }

  tags = merge(
    local.common_tags,
    coalesce(each.value.tags, {})
  )
}

resource "azurerm_role_assignment" "storage_account" {
  for_each = local.storage_account_role_assignments

  scope                = azurerm_storage_account.this[each.value.sa_key].id
  role_definition_name = each.value.role
  principal_id         = local.principal_object_ids["${each.value.kind}/${each.value.principal}"]
}
