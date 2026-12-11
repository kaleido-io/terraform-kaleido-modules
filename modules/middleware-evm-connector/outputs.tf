output "service_id" {
  value       = kaleido_platform_service.this.id
  description = "ID of the EVMConnector service."
}

output "stack_id" {
  value       = kaleido_platform_stack.this.id
  description = "ID of the EVMConnectorStack."
}

output "runtime_id" {
  value       = kaleido_platform_runtime.this.id
  description = "ID of the EVMConnector runtime."
}

output "submission_flow_name" {
  value       = kaleido_platform_connector_flow.submission.name
  description = "Name of the deployed submission connector flow."
}

output "submission_flow_id" {
  value       = kaleido_platform_connector_flow.submission.id
  description = "ID of the deployed submission connector flow. Needed to bind a workflow subflow to it - subflow bindings take an ID, not a name."
}

output "query_flow_name" {
  value       = kaleido_platform_connector_flow.query.name
  description = "Name of the deployed query connector flow."
}

output "query_flow_id" {
  value       = kaleido_platform_connector_flow.query.id
  description = "ID of the deployed query connector flow. Needed to bind a workflow subflow to it - subflow bindings take an ID, not a name."
}

output "flow_ids" {
  value = {
    submission = kaleido_platform_connector_flow.submission.id
    query      = kaleido_platform_connector_flow.query.id
  }
  description = "Map of connector flow name to deployed flow ID."
}

output "flow_versions" {
  value       = local.flow_deployed_version
  description = "Map of connector flow name to the template version it is deployed at."
}

output "config_type_versions" {
  value       = { for t, c in kaleido_platform_connector_config_type.this : t => c.version }
  description = "Map of config type name to the template version it is deployed at."
}
output "standard_api_versions" {
  value       = local.standard_api_deployed_version
  description = "Map of standard API name to the template version it is deployed at."
}
output "latest_flow_versions" {
  value       = { for f, d in data.kaleido_platform_connector_template_versions.flow : f => d.latest }
  description = "Map of connector flow name to the newest template version the connector service stores."
}

output "standard_api_name" {
  value       = kaleido_platform_connector_standard_api.evm.name
  description = "Name of the deployed EVM standard API."
}

output "standard_api_id" {
  value       = kaleido_platform_connector_standard_api.evm.id
  description = "ID of the deployed EVM standard API."
}

output "utilities_api_id" {
  value       = one(kaleido_platform_connector_standard_api.utilities[*].id)
  description = "ID of the deployed EVM utilities standard API, or null when deploy_utilities_api is false."
}

output "stream_factories" {
  value = {
    block_events       = kaleido_platform_connector_stream_factory.block_events.id
    transaction_events = kaleido_platform_connector_stream_factory.transaction_events.id
  }
  description = "IDs of the deployed connector stream factories."
}

output "stream_factory_versions" {
  value = {
    blockEvents       = kaleido_platform_connector_stream_factory.block_events.version
    transactionEvents = kaleido_platform_connector_stream_factory.transaction_events.version
  }
  description = "Map of stream factory name to the template version it is deployed at; null on a connector runtime that does not record stream factory versions."
}

# Duplicate profile names are skipped here so that the submission flow's precondition, which names
# them, is the error reported rather than a duplicate key.
output "config_profiles" {
  value       = { for k, v in kaleido_platform_connector_config_profile.this : v.name => v.id if !contains(local.duplicate_profile_names, v.name) }
  description = "Map of config profile name to its ID. A config type's default profile is named after the type (evm.gasPricing); other profiles have the names they were given."
}

output "config_profile_values" {
  value       = { for k, j in local.profile_value_json : local.profile_specs[k].name => j if !contains(local.duplicate_profile_names, local.profile_specs[k].name) }
  description = "Map of config profile name to the JSON value of its deployed config profile - the caller's value merged into the chain default from the platform catalog, or {} (the connector's defaults) where neither sets anything."
}

output "chain_defaults" {
  value       = local.chain_profile_values
  description = "Map of config-type name to the platform catalog's default value (JSON) that this connector uses: held from when it was deployed, or current when track_chain_defaults is set."
}
