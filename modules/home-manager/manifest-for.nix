{
  cfg,
  suffix,
  pkgs,
  lib,
}:
pkgs.writeTextFile {
  name = "manifest${suffix}.json";
  text = builtins.toJSON {
    secrets = builtins.attrValues cfg.secrets;
    templates = builtins.attrValues cfg.templates;
    secretsMountPoint = cfg.defaultSecretsMountPoint;
    symlinkPath = cfg.defaultSymlinkPath;
    keepGenerations = cfg.keepGenerations;
    inherit (cfg) decryptionOrder;
    gnupgHome = cfg.gnupg.home;
    sshKeyPaths = cfg.gnupg.sshKeyPaths;
    ageKeyFile = cfg.age.keyFile;
    ageSshKeyFile = cfg.age.sshKeyFile;
    ageSshKeyCmd = cfg.age.sshKeyCmd;
    ageSshKeyPaths = cfg.age.sshKeyPaths;
    placeholderBySecretName = lib.optionalAttrs (cfg.templates != { }) (
      lib.mapAttrs' (key: secret: lib.nameValuePair secret.name cfg.placeholder.${key}) cfg.secrets
    );
    userMode = true;
    logging = {
      keyImport = builtins.elem "keyImport" cfg.log;
      secretChanges = builtins.elem "secretChanges" cfg.log;
    };
  };
  checkPhase = ''
    ${cfg.package}/bin/sops-install-secrets -check-mode=${
      if cfg.validateSopsFiles then "sopsfile" else "manifest"
    } "$out"
  '';
}
