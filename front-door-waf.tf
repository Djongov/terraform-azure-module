locals {
  front_door_waf_policies                    = var.front_door_waf_policies != null ? var.front_door_waf_policies : {}
  front_door_waf_common_custom_rules         = var.front_door_waf_common_custom_rules != null ? var.front_door_waf_common_custom_rules : {}
  front_door_waf_common_exclusions           = var.front_door_waf_common_exclusions != null ? var.front_door_waf_common_exclusions : {}
  front_door_waf_common_rule_group_overrides = var.front_door_waf_common_rule_group_overrides != null ? var.front_door_waf_common_rule_group_overrides : {}

  # Block page served when a policy does not set custom_block_response_body. Self-contained (no external
  # resources); shows the {{azure-ref}} tracking ID for the visitor to quote when asking for help.
  front_door_waf_default_block_response_body = base64encode(<<-EOT
    <!DOCTYPE html>
    <html lang="en">
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1.0">
      <title>Request Blocked</title>
      <style>
        body { font-family: sans-serif; text-align: center; background: #fff; color: #222; }
        p { font-size: 1.2rem; }
        .ref { display: inline-block; margin: 10px auto; padding: 1rem; background: dimgray; color: #fff; font-family: monospace; font-size: 1.2rem; word-break: break-all; user-select: all; }
      </style>
    </head>
    <body>
      <h1>Your request has been blocked</h1>
      <p>If you believe this request was blocked in error, please contact support and quote this reference:</p>
      <div class="ref">{{azure-ref}}</div>
    </body>
    </html>
  EOT
  )

  # Policy-level settings merged with the module-wide front_door_waf_common_* inputs
  front_door_waf_policy_settings = {
    for p_key, p in local.front_door_waf_policies : p_key => {
      custom_rules = merge(p.include_common_rules ? local.front_door_waf_common_custom_rules : {}, p.custom_rules)

      managed_rule_sets = {
        for rs_key, rs in p.managed_rule_sets : rs_key => {
          type    = rs.type
          version = rs.version
          action  = rs.action

          exclusions = concat(
            p.include_common_rules ? [
              for e in values(local.front_door_waf_common_exclusions) : {
                match_variable = e.match_variable
                operator       = e.operator
                selector       = e.selector
              } if e.rule_set_type == rs.type
            ] : [],
            rs.exclusions,
          )

          # One override per rule group: common and policy exclusions are combined; for the same rule ID the
          # policy's rule settings win.
          overrides = {
            for group in distinct(concat(
              keys(rs.overrides),
              p.include_common_rules ? [for k, g in local.front_door_waf_common_rule_group_overrides : coalesce(g.rule_group_name, k) if g.rule_set_type == rs.type] : [],
              )) : group => {
              exclusions = concat(
                p.include_common_rules ? flatten([
                  for k, g in local.front_door_waf_common_rule_group_overrides : g.exclusions if coalesce(g.rule_group_name, k) == group && g.rule_set_type == rs.type
                ]) : [],
                try(rs.overrides[group].exclusions, []),
              )
              rules = merge(
                p.include_common_rules ? merge([
                  for k, g in local.front_door_waf_common_rule_group_overrides : g.rules if coalesce(g.rule_group_name, k) == group && g.rule_set_type == rs.type
                ]...) : {},
                try(rs.overrides[group].rules, {}),
              )
            }
          }
        }
      }
    }
  }
}

resource "azurerm_cdn_frontdoor_firewall_policy" "this" {
  for_each = local.front_door_waf_policies

  # Firewall policy names allow letters and digits only
  name                                      = each.value.name != null ? each.value.name : substr(replace("${local.project_short_name}${each.key}waf${var.environment}", "/[^0-9A-Za-z]/", ""), 0, 128)
  resource_group_name                       = coalesce(each.value.resource_group_name, azurerm_resource_group.this.name)
  sku_name                                  = each.value.sku_name
  mode                                      = each.value.mode
  enabled                                   = each.value.enabled
  redirect_url                              = each.value.redirect_url
  custom_block_response_status_code         = each.value.custom_block_response_status_code
  custom_block_response_body                = each.value.custom_block_response_body != null ? each.value.custom_block_response_body : local.front_door_waf_default_block_response_body
  js_challenge_cookie_expiration_in_minutes = each.value.js_challenge_cookie_expiration_in_minutes
  captcha_cookie_expiration_in_minutes      = each.value.captcha_cookie_expiration_in_minutes
  request_body_check_enabled                = each.value.request_body_check_enabled

  dynamic "custom_rule" {
    for_each = local.front_door_waf_policy_settings[each.key].custom_rules
    content {
      name                           = custom_rule.value.name != null ? custom_rule.value.name : replace(custom_rule.key, "/[^0-9A-Za-z]/", "")
      enabled                        = custom_rule.value.enabled
      priority                       = custom_rule.value.priority
      type                           = custom_rule.value.type
      action                         = custom_rule.value.action
      rate_limit_duration_in_minutes = custom_rule.value.rate_limit_duration_in_minutes
      rate_limit_threshold           = custom_rule.value.rate_limit_threshold

      dynamic "match_condition" {
        for_each = custom_rule.value.match_conditions
        content {
          match_variable     = match_condition.value.match_variable
          operator           = match_condition.value.operator
          match_values       = match_condition.value.match_values
          selector           = match_condition.value.selector
          transforms         = match_condition.value.transforms
          negation_condition = match_condition.value.negate_condition
        }
      }
    }
  }

  dynamic "managed_rule" {
    for_each = local.front_door_waf_policy_settings[each.key].managed_rule_sets
    content {
      type    = managed_rule.value.type
      version = managed_rule.value.version
      action  = managed_rule.value.action

      dynamic "exclusion" {
        for_each = managed_rule.value.exclusions
        content {
          match_variable = exclusion.value.match_variable
          operator       = exclusion.value.operator
          selector       = exclusion.value.selector
        }
      }

      dynamic "override" {
        for_each = managed_rule.value.overrides
        content {
          rule_group_name = override.key

          dynamic "exclusion" {
            for_each = override.value.exclusions
            content {
              match_variable = exclusion.value.match_variable
              operator       = exclusion.value.operator
              selector       = exclusion.value.selector
            }
          }

          dynamic "rule" {
            for_each = override.value.rules
            content {
              rule_id = rule.key
              enabled = rule.value.enabled
              action  = rule.value.action

              dynamic "exclusion" {
                for_each = rule.value.exclusions
                content {
                  match_variable = exclusion.value.match_variable
                  operator       = exclusion.value.operator
                  selector       = exclusion.value.selector
                }
              }
            }
          }
        }
      }
    }
  }

  dynamic "log_scrubbing" {
    for_each = each.value.log_scrubbing != null ? [each.value.log_scrubbing] : []
    content {
      enabled = log_scrubbing.value.enabled

      dynamic "scrubbing_rule" {
        for_each = log_scrubbing.value.rules
        content {
          enabled        = scrubbing_rule.value.enabled
          match_variable = scrubbing_rule.value.match_variable
          operator       = scrubbing_rule.value.operator
          selector       = scrubbing_rule.value.selector
        }
      }
    }
  }

  tags = merge(local.common_tags, coalesce(each.value.tags, {}))
}
