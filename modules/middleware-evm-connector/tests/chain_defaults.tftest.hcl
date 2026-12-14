# Chain defaults from the platform catalog, against a mocked connector service.

mock_provider "kaleido" {
  mock_data "kaleido_platform_connector_template_versions" {
    defaults = {
      latest = null
    }
  }
  mock_data "kaleido_platform_catalog_web3ecosystem_defaults" {
    defaults = {
      config_profiles = {
        "evm.confirmations" = "{\"count\":12}"
      }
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
  ecosystem = {
    name        = "ethereum"
    displayName = "Ethereum"
  }
}

# A caller's depends_on defers the catalog read until apply, so the catalog's results are unknown
# when the plan is made. The apply must still work: which chain defaults are held cannot depend on
# what the catalog returns. Once applied, each config type the catalog has a default for holds it.
run "with_a_module_depends_on" {
  module {
    source = "./tests/depends_on"
  }
  assert {
    condition     = length(output.chain_defaults) == 1 && output.chain_defaults["evm.confirmations"] == "{\"count\":12}"
    error_message = "only evm.confirmations has a chain default in the catalog, got ${jsonencode(output.chain_defaults)}"
  }
}
