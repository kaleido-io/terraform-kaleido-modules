# How the module handles template versions, against a mocked connector service: a runtime from
# before template versions (which lists none), and one that has them. Run with `terraform test`.

mock_provider "kaleido" {
  # By default, a connector runtime from before template versions: nothing is listed, so there is
  # no latest version.
  mock_data "kaleido_platform_connector_template_versions" {
    defaults = {
      latest = null
    }
  }
  # The connector flow checks it is given profile IDs, not names
  mock_resource "kaleido_platform_connector_config_profile" {
    defaults = {
      id = "fcp:mockprofl0"
    }
  }
}

variables {
  environment_id         = "e:test"
  key_manager_service_id = "s:keys"
}

# The whole connector applies, and every check evaluates, with no latest version reported. A
# check that built its message from the null latest version used to fail the apply here.
run "no_versions_nothing_requested" {}

run "no_versions_flow_version_requested" {
  command = plan
  variables {
    flow_versions = { submission = "latest" }
  }
  expect_failures = [terraform_data.template_versions_supported]
}

run "no_versions_config_type_version_requested" {
  command = plan
  variables {
    config_type_versions = { "evm.gasPricing" = "latest" }
  }
  expect_failures = [terraform_data.template_versions_supported]
}

run "no_versions_standard_api_version_requested" {
  command = plan
  variables {
    standard_api_versions = { evm = "2026.09.0" }
  }
  expect_failures = [terraform_data.template_versions_supported]
}

run "no_versions_stream_factory_version_requested" {
  command = plan
  variables {
    stream_factory_versions = { blockEvents = "latest" }
  }
  expect_failures = [kaleido_platform_connector_stream_factory.block_events]
}

run "held_behind_latest_warns" {
  override_data {
    target = data.kaleido_platform_connector_template_versions.flow
    values = { latest = "2026.12.0" }
  }
  override_data {
    target = data.kaleido_platform_connector_template_versions.standard_api
    values = { latest = "2026.12.0" }
  }
  override_data {
    target = data.kaleido_platform_connector_template_versions.config_type
    values = { latest = "2026.12.0" }
  }
  override_data {
    target = data.kaleido_platform_connector_template_versions.stream_factory
    values = { latest = "2026.12.0" }
  }
  override_resource {
    target = kaleido_platform_connector_flow.submission
    values = { version = "2026.11.0" }
  }
  override_resource {
    target = kaleido_platform_connector_flow.query
    values = { version = "2026.11.0" }
  }
  override_resource {
    target = kaleido_platform_connector_standard_api.evm
    values = { version = "2026.11.0" }
  }
  override_resource {
    target = kaleido_platform_connector_config_type.this
    values = { version = "2026.11.0" }
  }
  override_resource {
    target = kaleido_platform_connector_stream_factory.block_events
    values = { version = "2026.11.0" }
  }
  override_resource {
    target = kaleido_platform_connector_stream_factory.transaction_events
    values = { version = "2026.11.0" }
  }
  expect_failures = [
    check.flow_versions_current,
    check.standard_api_versions_current,
    check.config_type_versions_current,
    check.stream_factory_versions_current,
  ]
}

run "latest_resolves_to_the_reported_version" {
  variables {
    flow_versions         = { submission = "latest", query = "latest" }
    standard_api_versions = { evm = "latest" }
    config_type_versions = {
      "evm.confirmations"            = "latest"
      "evm.gasEstimation"            = "latest"
      "evm.gasPricing"               = "latest"
      "evm.nonceAssignment"          = "latest"
      "evm.prioritization"           = "latest"
      "evm.submission"               = "latest"
      "evm.transactionSerialization" = "latest"
      "evm.blockEventsConfig"        = "latest"
      "evm.transactionEventsConfig"  = "latest"
      "evm.contractEventListener"    = "latest"
    }
    stream_factory_versions = { blockEvents = "latest", transactionEvents = "latest" }
  }
  override_data {
    target = data.kaleido_platform_connector_template_versions.flow
    values = { latest = "2026.12.0" }
  }
  override_data {
    target = data.kaleido_platform_connector_template_versions.standard_api
    values = { latest = "2026.12.0" }
  }
  override_data {
    target = data.kaleido_platform_connector_template_versions.config_type
    values = { latest = "2026.12.0" }
  }
  override_data {
    target = data.kaleido_platform_connector_template_versions.stream_factory
    values = { latest = "2026.12.0" }
  }
  assert {
    condition     = kaleido_platform_connector_flow.submission.version == "2026.12.0" && kaleido_platform_connector_flow.query.version == "2026.12.0"
    error_message = "flows set to latest should be at the reported latest version"
  }
  assert {
    condition     = kaleido_platform_connector_standard_api.evm.version == "2026.12.0"
    error_message = "the evm standard API set to latest should be at the reported latest version"
  }
  assert {
    condition     = kaleido_platform_connector_config_type.this["evm.gasPricing"].version == "2026.12.0"
    error_message = "evm.gasPricing set to latest should be at the reported latest version"
  }
  assert {
    condition     = kaleido_platform_connector_stream_factory.block_events.version == "2026.12.0" && kaleido_platform_connector_standard_stream.new_blocks.stream_factory_version == "2026.12.0"
    error_message = "blockEvents set to latest, and newBlocks following it, should be at the reported latest version"
  }
}
