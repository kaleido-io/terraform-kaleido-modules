# The module as a caller often uses it: depending on something created in the same apply, which
# defers the module's data sources until apply.
terraform {
  required_providers {
    kaleido = {
      source = "kaleido-io/kaleido"
    }
  }
}

variable "ecosystem" {
  type = object({ name = string, displayName = string })
}

resource "terraform_data" "dependency" {}

module "evm" {
  source                 = "../.."
  environment_id         = "e:test"
  key_manager_service_id = "s:keys"
  ecosystem              = var.ecosystem
  depends_on             = [terraform_data.dependency]
}

output "chain_defaults" {
  value = module.evm.chain_defaults
}
