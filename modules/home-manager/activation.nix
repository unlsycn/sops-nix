{
  config,
  cfg,
  suffix,
  lib,
  pkgs,
}:
let
  service = "sops-nix${suffix}";
  manifest = import ./manifest-for.nix {
    inherit
      cfg
      suffix
      lib
      pkgs
      ;
  };
  inherit (config.systemd.user) systemctlPath;
  inherit (cfg.activation) mode target;

  escapedAgeKeyFile = lib.escapeShellArg cfg.age.keyFile;

  script = toString (
    pkgs.writeShellScript "sops-nix-user${suffix}" (
      lib.optionalString cfg.age.generateKey ''
        if [[ ! -f ${escapedAgeKeyFile} ]]; then
          echo generating machine-specific age key...
          ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname ${escapedAgeKeyFile})"
          # age-keygen sets 0600 by default, no need to chmod.
          ${pkgs.age}/bin/age-keygen -o ${escapedAgeKeyFile}
        fi
      ''
      + ''
        exec ${cfg.package}/bin/sops-install-secrets -ignore-passwd ${manifest}
      ''
    )
  );
in
{
  inherit script;

  services = {
    ${service} = {
      Unit = {
        Description = "${service} activation";
        X-SwitchMethod = lib.mkIf (mode != "sync") "keep-old";
      }
      // lib.optionalAttrs (mode == "async") {
        After = [ target ];
        PartOf = [ target ];
      };
      Service = {
        Type = "oneshot";
        Environment = builtins.concatStringsSep " " (
          lib.mapAttrsToList (key: value: "'${key}=${value}'") cfg.environment
        );
        ExecStart = script;
      };
      Install.WantedBy = lib.optional (mode == "sync") target;
    };
  }
  // lib.optionalAttrs (mode == "async") {
    # sd-switch waits for wanted units and starts inactive ones on every switch.
    "${service}-request" = {
      Unit = {
        Description = "Request ${service} activation";
        PartOf = [ target ];
        X-Restart-Triggers = [ manifest ];
      };
      Service = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${systemctlPath} --user --no-block restart ${service}.service";
      };
      Install.WantedBy = [ target ];
    };
  };

  activation = lib.optionalAttrs (mode == "sync") {
    ${service} = lib.hm.dag.entryAfter [ "reloadSystemd" ] ''
      systemdStatus=$(${systemctlPath} --user is-system-running 2>&1 || true)
      if [[ $systemdStatus == 'running' || $systemdStatus == 'degraded' ]]; then
        run ${systemctlPath} --user restart ${service}.service
      else
        echo "User systemd daemon not running. ${service} will start at login."
      fi
      unset systemdStatus
    '';
  };
}
