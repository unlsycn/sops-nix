{ lib, ... }:
{
  options.sops.decryptionOrder = lib.mkOption {
    type = lib.types.listOf (
      lib.types.enum [
        "age"
        "pgp"
        "kms"
        "gcp_kms"
        "azure_kv"
        "hc_vault"
        "hckms"
      ]
    );
    default = [ ];
    example = [
      "age"
      "pgp"
    ];
    description = ''
      Key types to try first in each SOPS key group, in order.
      Other types remain available as fallbacks. An empty list uses
      SOPS_DECRYPTION_ORDER if set, otherwise the library's original order.
    '';
  };
}
