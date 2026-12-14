# ─── Stack + Runtime + Service ────────────────────────────────────────────────

resource "kaleido_platform_stack" "this" {
  environment = var.environment_id
  name        = var.stack_name
  type        = "web3_middleware"
  sub_type    = "EVMConnectorStack"
}

resource "kaleido_platform_runtime" "this" {
  type        = "EVMConnector"
  name        = var.connector_name
  environment = var.environment_id
  stack_id    = kaleido_platform_stack.this.id
  size        = var.runtime_size
  zone        = var.runtime_zone
  config_json = jsonencode({})
}

resource "kaleido_platform_service" "this" {
  type        = "EVMConnector"
  name        = var.connector_name
  environment = var.environment_id
  stack_id    = kaleido_platform_stack.this.id
  runtime     = kaleido_platform_runtime.this.id

  config_json = jsonencode(merge(
    { keyManager = { id = var.key_manager_service_id } },
    var.ecosystem != null ? { ecosystem = var.ecosystem } : {},
    var.network != null ? { network = var.network } : {},
    var.evm_gateway_service_id != null ? { evmGateway = { id = var.evm_gateway_service_id } } : {},
    var.jsonrpc_url != null ? { url = var.jsonrpc_url } : {},
    # The upstream evm-connector-service-config schema rejects inlined
    # username/password under `auth`; basic-auth credentials must be supplied
    # via a credSet on the service. Reference the credSet by name here, and
    # the actual values are set in `cred_sets` below.
    var.jsonrpc_auth != null ? { auth = { credSetRef = "rpc_auth" } } : {},
  ))

  cred_sets = var.jsonrpc_auth != null ? {
    rpc_auth = {
      type = "basic_auth"
      basic_auth = {
        username = var.jsonrpc_auth.username
        password = var.jsonrpc_auth.password
      }
    }
  } : {}

  database_name = var.database_name
}

# ─── Config types (template ensure / version pin) ─────────────────────────────

locals {
  config_types = toset([
    "evm.confirmations",
    "evm.gasEstimation",
    "evm.gasPricing",
    "evm.nonceAssignment",
    "evm.prioritization",
    "evm.submission",
    "evm.transactionSerialization",
    "evm.blockEventsConfig",
    "evm.transactionEventsConfig",
    "evm.contractEventListener",
  ])

  # Optional config types of the submission flow get a profile, and a binding, only when set - the
  # same as configuring the connector in the console, which deploys the type and leaves it unbound.
  optional_profile_values = {
    for t, v in { "evm.prioritization" = var.prioritization } : t => v if v != null
  }

  # Config types with a single profile.
  single_profile_values = merge({
    "evm.confirmations"           = var.confirmations
    "evm.nonceAssignment"         = var.nonce_assignment
    "evm.blockEventsConfig"       = var.block_events
    "evm.transactionEventsConfig" = var.transaction_events
    "evm.contractEventListener"   = var.contract_event_listener
  }, local.optional_profile_values)

  # Config types that can have several profiles, one of which a transaction can select by name.
  selectable_config_types = ["evm.gasEstimation", "evm.gasPricing", "evm.submission", "evm.transactionSerialization"]
  selectable_profile_values = {
    "evm.gasEstimation"            = var.gas_estimation
    "evm.gasPricing"               = var.gas_pricing
    "evm.submission"               = var.submission
    "evm.transactionSerialization" = var.transaction_serialization
  }
  selectable_profile_names = { for t, profiles in local.selectable_profile_values : t => keys(profiles) }

  # Every profile the module deploys, with its value as JSON (null where nothing is set). A config
  # type's default profile is keyed and named by the config type; the other profiles of a selectable
  # type are keyed "<config type>/<name>" and named as the caller wrote them.
  profile_specs = merge(
    { for t, v in local.single_profile_values : t => { type = t, name = t, json = jsonencode(v) } },
    { for t, profiles in local.selectable_profile_values : t => { type = t, name = t, json = jsonencode(lookup(profiles, "default", null)) } },
    merge([
      for t, profiles in local.selectable_profile_values : {
        for n, v in profiles : "${t}/${n}" => { type = t, name = n, json = jsonencode(v) } if n != "default"
      }
    ]...),
  )

  # Profile names are unique per connector service, across config types: names given to more than
  # one selectable type, or that are a config type's name (used by the default profiles).
  duplicate_profile_names = distinct(concat(
    [for n in flatten(values(local.selectable_profile_names)) : n if n != "default" && length([for names in values(local.selectable_profile_names) : 1 if contains(names, n)]) > 1],
    [for n in flatten(values(local.selectable_profile_names)) : n if contains(local.config_types, n)],
  ))

  # The submission flow's config types. Each binds the profile submission_config_profiles names,
  # or its default profile.
  submission_config_types = concat([
    "evm.confirmations",
    "evm.gasEstimation",
    "evm.gasPricing",
    "evm.nonceAssignment",
    "evm.submission",
    "evm.transactionSerialization",
  ], keys(local.optional_profile_values))
  # Every config type the submission flow declares, including optional ones that are not set.
  submission_flow_config_types = [
    "evm.confirmations", "evm.gasEstimation", "evm.gasPricing", "evm.nonceAssignment",
    "evm.prioritization", "evm.submission", "evm.transactionSerialization",
  ]
  submission_bound_profile = {
    for t in local.submission_config_types : t => (
      try(var.submission_config_profiles[t].profile, "default") == "default" ? t : "${t}/${var.submission_config_profiles[t].profile}"
    )
  }
}

# The template versions the connector service stores for each config type, for "latest" and for the
# check below.
data "kaleido_platform_connector_template_versions" "config_type" {
  for_each    = local.config_types
  environment = var.environment_id
  service     = kaleido_platform_service.this.id
  type        = "config_type"
  name        = each.key
}

resource "kaleido_platform_connector_config_type" "this" {
  for_each    = local.config_types
  environment = var.environment_id
  service     = kaleido_platform_service.this.id
  name        = each.key
  # The latest stored, or null - held at its deployed version by the provider.
  version = lookup(var.config_type_versions, each.key, null) == "latest" ? data.kaleido_platform_connector_template_versions.config_type[each.key].latest : null
  # Nothing is deployed if a version is asked for that this runtime cannot give.
  depends_on = [terraform_data.template_versions_supported]
}

locals {
  # Held config types the connector service now stores a newer version of.
  held_config_type_upgrades = {
    for t, d in data.kaleido_platform_connector_template_versions.config_type : t => d.latest
    if !contains(keys(var.config_type_versions), t) && d.latest != null && kaleido_platform_connector_config_type.this[t].version != d.latest
  }
}

check "config_type_versions_current" {
  assert {
    condition     = length(local.held_config_type_upgrades) == 0
    error_message = "Newer config type versions are available: ${join(", ", [for t, v in local.held_config_type_upgrades : "${t} ${kaleido_platform_connector_config_type.this[t].version} -> ${v}"])}. Held config types stay at their deployed version. To upgrade, set config_type_versions, e.g. { ${join(", ", [for t, v in local.held_config_type_upgrades : "\"${t}\" = \"latest\""])} }."
  }
}

# ─── Chain defaults (platform catalog) ─────────────────────────────────────────

# The platform catalog's default profile values for the ecosystem and network - the values the
# console applies when it configures a connector. There are none for a chain with no ecosystem.
data "kaleido_platform_catalog_web3ecosystem_defaults" "chain" {
  count     = var.ecosystem == null ? 0 : 1
  ecosystem = var.ecosystem.name
  network   = try(var.network.name, null)
}

# The chain defaults as they were when first applied, one per config type, so a change to the catalog
# never silently changes a deployed connector. A new ecosystem or network takes a fresh copy.
#
# One per config type the module deploys, not per entry the catalog returns: a caller's depends_on
# defers the catalog read until apply, and the set of instances has to be known when the plan is made.
# A config type the catalog had no default for holds null, and takes the catalog's current default
# instead (below) - so a default the catalog adds later is picked up, and shows in the plan as a
# change to that profile.
resource "terraform_data" "chain_default" {
  for_each         = var.track_chain_defaults || var.ecosystem == null ? toset([]) : local.config_types
  input            = lookup(local.catalog_profile_values, each.key, null)
  triggers_replace = [try(var.ecosystem.name, null), try(var.network.name, null)]
  lifecycle {
    ignore_changes = [input]
  }
}

locals {
  # JSON-encoded profile values, keyed by config type.
  catalog_profile_values = try(data.kaleido_platform_catalog_web3ecosystem_defaults.chain[0].config_profiles, {})
  chain_profile_values = var.track_chain_defaults ? local.catalog_profile_values : {
    for t, d in terraform_data.chain_default : t => coalesce(d.output, lookup(local.catalog_profile_values, t, null))
    if d.output != null || lookup(local.catalog_profile_values, t, null) != null
  }

  # Each profile's value is the caller's merged into the chain default: settings the caller leaves out,
  # or null, keep the chain's value. The merge is also made against the catalog's current defaults, to
  # tell when a held default that has since changed would change a deployed profile.
  # Every profile of a config type is merged into that type's chain default.
  profile_value_json = {
    for k, p in local.profile_specs : k => provider::kaleido::merge_json(lookup(local.chain_profile_values, p.type, "{}"), p.json)
  }
  current_profile_value_json = {
    for k, p in local.profile_specs : k => provider::kaleido::merge_json(lookup(local.catalog_profile_values, p.type, "{}"), p.json)
  }

  # Profiles whose value would change if the catalog's current defaults were taken.
  stale_chain_defaults = sort([
    for k, j in local.profile_value_json : local.profile_specs[k].name if local.current_profile_value_json[k] != j
  ])
}

check "chain_defaults_current" {
  assert {
    condition     = length(local.stale_chain_defaults) == 0
    error_message = "The platform catalog's chain defaults have changed since this connector was deployed, which would change the ${join(", ", local.stale_chain_defaults)} profiles. The deployed profiles keep the values they were given. To take the current defaults, set track_chain_defaults = true, or replace module.<name>.terraform_data.chain_default."
  }
}

# ─── Config profiles ──────────────────────────────────────────────────────────

resource "kaleido_platform_connector_config_profile" "this" {
  for_each    = local.profile_specs
  environment = var.environment_id
  service     = kaleido_platform_service.this.id
  name        = each.value.name
  config_type = each.value.type
  value_json  = local.profile_value_json[each.key]
  depends_on  = [kaleido_platform_connector_config_type.this]
}

# ─── Connector flows ──────────────────────────────────────────────────────────

locals {
  # The connector flows this module deploys. To add one, add it here, add its
  # kaleido_platform_connector_flow resource below, and add it to flow_deployed_version.
  connector_flows = ["submission", "query"]
}

# The template versions the connector service stores for each flow, for "latest" and for the check
# below. On a connector's first deploy these are read during apply, once the service exists.
data "kaleido_platform_connector_template_versions" "flow" {
  for_each    = toset(local.connector_flows)
  environment = var.environment_id
  service     = kaleido_platform_service.this.id
  type        = "connector_flow"
  name        = each.key
}

locals {
  # Each flow's version: pinned, the latest stored ("latest"), or null - held at its deployed version
  # by the provider, which deploys the latest version when the flow is first created.
  flow_version = {
    for f, d in data.kaleido_platform_connector_template_versions.flow : f => (
      lookup(var.flow_versions, f, null) == "latest" ? d.latest : lookup(var.flow_versions, f, null)
    )
  }
  # A pinned submission version as one comparable number (2026.09.0 is 202600090000), or null when the
  # flow is held or tracks latest. Terraform does not short-circuit ||, so comparisons with it must
  # handle the null themselves.
  submission_pin = can(regex("^[0-9]+\\.[0-9]+\\.[0-9]+$", lookup(var.flow_versions, "submission", ""))) ? sum([
    for i, p in split(".", var.flow_versions["submission"]) : tonumber(p) * pow(10000, 2 - i)
  ]) : null

  flow_deployed_version = {
    submission = kaleido_platform_connector_flow.submission.version
    query      = kaleido_platform_connector_flow.query.version
  }

  # Held flows the connector service now stores a newer version of.
  held_flow_upgrades = {
    for f, d in data.kaleido_platform_connector_template_versions.flow : f => d.latest
    if !contains(keys(var.flow_versions), f) && d.latest != null && local.flow_deployed_version[f] != d.latest
  }
}

check "flow_versions_current" {
  assert {
    condition     = length(local.held_flow_upgrades) == 0
    error_message = "Newer connector flow versions are available: ${join(", ", [for f, v in local.held_flow_upgrades : "${f} ${local.flow_deployed_version[f]} -> ${v}"])}. Held flows stay at their deployed version. To upgrade, set flow_versions, e.g. { ${join(", ", [for f, v in local.held_flow_upgrades : "${f} = \"${v}\""])} } to pin, or \"latest\" to track."
  }
}

# A connector runtime from before template versions lists none, so nothing reports a latest
# version. Asking for a version there is refused, rather than ignored.
locals {
  version_requests = merge(
    { for f, v in var.flow_versions : "flow_versions.${f}" => try(data.kaleido_platform_connector_template_versions.flow[f].latest, null) },
    { for a, v in var.standard_api_versions : "standard_api_versions.${a}" => try(data.kaleido_platform_connector_template_versions.standard_api[a].latest, null) },
    { for t, v in var.config_type_versions : "config_type_versions[\"${t}\"]" => try(data.kaleido_platform_connector_template_versions.config_type[t].latest, null) },
  )
  unversioned_requests = sort([for k, latest in local.version_requests : k if latest == null])
}

resource "terraform_data" "template_versions_supported" {
  lifecycle {
    precondition {
      condition     = length(local.unversioned_requests) == 0
      error_message = "This connector runtime does not support template versions, so these cannot be set: ${join(", ", local.unversioned_requests)}. Upgrade the environment, or remove them."
    }
  }
}

resource "kaleido_platform_connector_flow" "submission" {
  environment = var.environment_id
  service     = kaleido_platform_service.this.id
  name        = "submission"
  version     = local.flow_version["submission"]
  # Bound by ID, not name: the connector resolves a profile once, at deploy or upgrade, so a profile
  # replaced under the same name would leave the flow on the deleted one with no diff in the plan.
  # A jsonata expression selects a profile by name per transaction, falling back to the bound one
  # when it returns null.
  config_profiles = {
    for t in local.submission_config_types : t => {
      profile_id = kaleido_platform_connector_config_profile.this[local.submission_bound_profile[t]].id
      jsonata    = try(var.submission_config_profiles[t].jsonata, null)
    }
  }

  lifecycle {
    precondition {
      condition     = length(local.duplicate_profile_names) == 0
      error_message = "Config profile names are unique per connector, across config types, and cannot be a config type's name. Rename: ${join(", ", local.duplicate_profile_names)}."
    }
  }
}

resource "kaleido_platform_connector_flow" "query" {
  environment = var.environment_id
  service     = kaleido_platform_service.this.id
  name        = "query"
  version     = local.flow_version["query"]
}

# ─── Stream factories ─────────────────────────────────────────────────────────

# The template versions the connector service stores for each stream factory, for "latest" and for
# the check below. On a connector runtime that does not version stream factories there are none, and
# latest is null.
data "kaleido_platform_connector_template_versions" "stream_factory" {
  for_each    = toset(local.stream_factories)
  environment = var.environment_id
  service     = kaleido_platform_service.this.id
  type        = "stream_factory"
  name        = each.key
}

locals {
  stream_factories = ["blockEvents", "transactionEvents"]
  # Each stream factory's version: the latest stored, or null - held at its deployed version by the
  # provider, which deploys the latest version when the factory is first created.
  stream_factory_version = {
    for f, d in data.kaleido_platform_connector_template_versions.stream_factory : f => (
      lookup(var.stream_factory_versions, f, null) == "latest" ? d.latest : null
    )
  }

  stream_factory_deployed_version = {
    blockEvents       = kaleido_platform_connector_stream_factory.block_events.version
    transactionEvents = kaleido_platform_connector_stream_factory.transaction_events.version
  }

  # Held stream factories the connector service now stores a newer version of. A runtime that does not
  # version stream factories has no latest version, so nothing to report.
  held_stream_factory_upgrades = {
    for f, d in data.kaleido_platform_connector_template_versions.stream_factory : f => d.latest
    if !contains(keys(var.stream_factory_versions), f) && d.latest != null && local.stream_factory_deployed_version[f] != d.latest
  }
}

check "stream_factory_versions_current" {
  assert {
    condition     = length(local.held_stream_factory_upgrades) == 0
    error_message = "Newer stream factory versions are available: ${join(", ", [for f, v in local.held_stream_factory_upgrades : "${f} ${coalesce(local.stream_factory_deployed_version[f], "unversioned")} -> ${v}"])}. Held stream factories stay at their deployed version. To upgrade, set stream_factory_versions, e.g. { ${join(", ", [for f, v in local.held_stream_factory_upgrades : "${f} = \"latest\""])} }."
  }
}

resource "kaleido_platform_connector_stream_factory" "block_events" {
  environment = var.environment_id
  service     = kaleido_platform_service.this.id
  name        = "blockEvents"
  version     = local.stream_factory_version["blockEvents"]
  depends_on  = [kaleido_platform_connector_config_type.this]

  lifecycle {
    precondition {
      condition     = !(lookup(var.stream_factory_versions, "blockEvents", null) == "latest" && data.kaleido_platform_connector_template_versions.stream_factory["blockEvents"].latest == null)
      error_message = "stream_factory_versions sets blockEvents to \"latest\", but this connector runtime does not record stream factory versions. Upgrade the environment, or remove blockEvents from stream_factory_versions."
    }
  }
}

resource "kaleido_platform_connector_stream_factory" "transaction_events" {
  environment = var.environment_id
  service     = kaleido_platform_service.this.id
  name        = "transactionEvents"
  version     = local.stream_factory_version["transactionEvents"]
  depends_on  = [kaleido_platform_connector_config_type.this]

  lifecycle {
    precondition {
      condition     = !(lookup(var.stream_factory_versions, "transactionEvents", null) == "latest" && data.kaleido_platform_connector_template_versions.stream_factory["transactionEvents"].latest == null)
      error_message = "stream_factory_versions sets transactionEvents to \"latest\", but this connector runtime does not record stream factory versions. Upgrade the environment, or remove transactionEvents from stream_factory_versions."
    }
  }
}

# ─── Standard API ─────────────────────────────────────────────────────────────

locals {
  standard_apis = ["evm", "utilities"]
  # The standard APIs the module deploys.
  deployed_standard_apis = var.deploy_utilities_api ? local.standard_apis : ["evm"]
}

# The template versions the connector service stores for each standard API the module deploys.
data "kaleido_platform_connector_template_versions" "standard_api" {
  for_each    = toset(local.deployed_standard_apis)
  environment = var.environment_id
  service     = kaleido_platform_service.this.id
  type        = "standard_api"
  name        = each.key
}

locals {
  # Each standard API's version: pinned, the latest stored ("latest"), or null - held at its deployed
  # version by the provider.
  standard_api_version = {
    for a, d in data.kaleido_platform_connector_template_versions.standard_api : a => (
      lookup(var.standard_api_versions, a, null) == "latest" ? d.latest : lookup(var.standard_api_versions, a, null)
    )
  }
  standard_api_deployed_version = merge(
    { evm = kaleido_platform_connector_standard_api.evm.version },
    var.deploy_utilities_api ? { utilities = kaleido_platform_connector_standard_api.utilities[0].version } : {},
  )
  # Held standard APIs the connector service now stores a newer version of.
  held_standard_api_upgrades = {
    for a, d in data.kaleido_platform_connector_template_versions.standard_api : a => d.latest
    if !contains(keys(var.standard_api_versions), a) && d.latest != null && local.standard_api_deployed_version[a] != d.latest
  }
}

check "standard_api_versions_current" {
  assert {
    condition     = length(local.held_standard_api_upgrades) == 0
    error_message = "Newer standard API versions are available: ${join(", ", [for a, v in local.held_standard_api_upgrades : "${a} ${local.standard_api_deployed_version[a]} -> ${v}"])}. Held standard APIs stay at their deployed version. To upgrade, set standard_api_versions, e.g. { ${join(", ", [for a, v in local.held_standard_api_upgrades : "${a} = \"${v}\""])} } to pin, or \"latest\" to track."
  }
}

resource "kaleido_platform_connector_standard_api" "evm" {
  environment = var.environment_id
  service     = kaleido_platform_service.this.id
  name        = "evm"
  version     = local.standard_api_version["evm"]
  # Keys are connector-flow TYPES (as declared by the upstream evm standard-api
  # template's subflowBindingTypes values), not binding names. The template's
  # `resolve` and `submit` bindings both require a flow of type `submission`.
  flow_type_bindings = {
    submission = kaleido_platform_connector_flow.submission.name
    query      = kaleido_platform_connector_flow.query.name
  }
}

resource "kaleido_platform_connector_standard_api" "utilities" {
  count       = var.deploy_utilities_api ? 1 : 0
  environment = var.environment_id
  service     = kaleido_platform_service.this.id
  name        = "utilities"
  version     = local.standard_api_version["utilities"]
  # Synchronous operations only, so it binds no connector flows.
  flow_type_bindings = {}
}

# ─── Standard streams ─────────────────────────────────────────────────────────

resource "kaleido_platform_connector_standard_stream" "new_blocks" {
  environment               = var.environment_id
  service                   = kaleido_platform_service.this.id
  name                      = "newBlocks"
  config_profile_name_or_id = kaleido_platform_connector_config_profile.this["evm.blockEventsConfig"].id
  # Rebuilt in place, keeping its position in the chain, whenever its stream factory is upgraded. The
  # reference also creates the factory before the stream, which is deployed from it.
  stream_factory_version = kaleido_platform_connector_stream_factory.block_events.version
}
