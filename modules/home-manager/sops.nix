{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isLinux isDarwin;
  defaults = config.sops;
  instance =
    name: cfg:
    import ./instance.nix {
      inherit
        name
        cfg
        defaults
        lib
        pkgs
        ;
      inherit (config.xdg) configHome;
    };
  base = instance null defaults;
  named = defaults.instances;
  active = lib.filterAttrs (_: cfg: cfg.secrets != { }) (named // { default = defaults; });
  activations = lib.mapAttrs (
    name: cfg:
    import ./activation.nix {
      inherit
        cfg
        config
        lib
        pkgs
        ;
      suffix = lib.optionalString (name != "default") "-${name}";
    }
  ) active;
  services = lib.concatMap (a: builtins.attrNames a.services) (builtins.attrValues activations);
  roots = cfg: [
    cfg.defaultSecretsMountPoint
    cfg.defaultSymlinkPath
  ];
  outputs =
    cfg: map (v: v.path) (builtins.attrValues cfg.secrets ++ builtins.attrValues cfg.templates);
  overlaps = a: b: a == b || lib.hasPrefix "${a}/" b || lib.hasPrefix "${b}/" a;
  checkInstance =
    name: cfg:
    let
      prefix = if name == "default" then "sops" else "sops.instances.${name}";
      gpg = lib.count lib.id [
        (cfg.gnupg.home != null)
        (cfg.gnupg.sshKeyPaths != [ ])
        cfg.gnupg.qubes-split-gpg.enable
      ];
      otherRoots = lib.concatMap roots (builtins.attrValues (builtins.removeAttrs active [ name ]));
    in
    [
      {
        assertion =
          gpg > 0
          || cfg.age.keyFile != null
          || cfg.age.sshKeyFile != null
          || cfg.age.sshKeyCmd != null
          || cfg.age.sshKeyPaths != [ ];
        message = "No key source configured for ${prefix}. Configure age or GnuPG for this instance.";
      }
      {
        assertion = gpg <= 1;
        message = "Configure at most one GnuPG key source for ${prefix}.";
      }
      {
        assertion =
          !cfg.gnupg.qubes-split-gpg.enable
          || (cfg.gnupg.qubes-split-gpg.domain != null && cfg.gnupg.qubes-split-gpg.domain != "");
        message = "${prefix}.gnupg.qubes-split-gpg.domain is required for Qubes Split GPG.";
      }
      {
        assertion = cfg.age.generateKey -> cfg.age.keyFile != null;
        message = "${prefix}.age.generateKey requires ${prefix}.age.keyFile.";
      }
      {
        assertion =
          !(overlaps cfg.defaultSecretsMountPoint cfg.defaultSymlinkPath)
          && !lib.any (dir: lib.any (overlaps dir) (roots cfg ++ outputs cfg)) otherRoots;
        message = "${prefix} must use separate generation and symlink directories and stay outside other instances' directories.";
      }
    ];
in
{
  options.sops = base.options // {
    instances = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule ({ name, config, ... }: instance name config));
      default = { };
      description = "Independent sets of secrets and templates with their own key sources and systemd services.";
    };
  };

  config = lib.mkMerge [
    {
      sops = base.config;
      assertions = lib.concatLists (lib.mapAttrsToList checkInstance active) ++ [
        {
          assertion = isLinux || (named == { } && defaults.activation.mode == "sync");
          message = "Named SOPS instances and async or manual activation require Linux Home Manager.";
        }
        {
          assertion = lib.all (n: n != "default" && builtins.match "[a-zA-Z0-9][a-zA-Z0-9_.-]*" n != null) (
            builtins.attrNames named
          );
          message = "SOPS instance names must start with a letter or digit and contain only letters, digits, dots, underscores and hyphens. The name 'default' is reserved.";
        }
        {
          assertion = lib.allUnique services;
          message = "SOPS instance names collide with generated systemd service names.";
        }
        {
          assertion = lib.allUnique (lib.concatMap outputs (builtins.attrValues active));
          message = "SOPS secrets and templates must have distinct output paths.";
        }
      ];

      home.sessionVariables =
        lib.mkIf (defaults.secrets != { } && defaults.gnupg.qubes-split-gpg.enable)
          {
            SOPS_GPG_EXEC = "qubes-gpg-client-wrapper";
          };
    }
    (lib.mkIf isLinux {
      systemd.user.services = lib.mergeAttrsList (lib.mapAttrsToList (_: a: a.services) activations);
      home.activation = lib.mergeAttrsList (lib.mapAttrsToList (_: a: a.activation) activations);
    })
    (lib.mkIf (isDarwin && defaults.secrets != { }) {
      launchd.agents.sops-nix = {
        enable = true;
        config = {
          Program = activations.default.script;
          EnvironmentVariables = defaults.environment;
          KeepAlive = false;
          RunAtLoad = true;
          StandardOutPath = "${config.home.homeDirectory}/Library/Logs/SopsNix/stdout";
          StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/SopsNix/stderr";
        };
      };
      home.activation.sops-nix =
        let
          domain-target = "gui/$(id -u ${config.home.username})";
        in
        ''
          /bin/launchctl bootout ${domain-target}/org.nix-community.home.sops-nix && true
          /bin/launchctl bootstrap ${domain-target} ${config.home.homeDirectory}/Library/LaunchAgents/org.nix-community.home.sops-nix.plist
        '';
    })
  ];
}
