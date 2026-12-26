{
  cfg,
  name,
  configHome,
  defaults,
  lib,
  pkgs,
}:
let
  secretType = lib.types.submodule (
    { name, ... }:
    {
      options = {
        name = lib.mkOption {
          type = lib.types.str;
          default = name;
          description = ''
            Name of the file used in /run/user/*/secrets
          '';
        };

        key = lib.mkOption {
          type = lib.types.str;
          default = if cfg.defaultSopsKey != null then cfg.defaultSopsKey else name;
          description = ''
            Key used to lookup in the sops file.
            To access nested data structures, use / as a separator.
            This option is ignored if format is binary.
            "" means whole file.
          '';
        };

        path = lib.mkOption {
          type = lib.types.str;
          default = "${cfg.defaultSymlinkPath}/${name}";
          description = ''
            Path where secrets are symlinked to.
            If the default is kept no other symlink is created.
            `%r` is replaced by $XDG_RUNTIME_DIR on linux or `getconf
            DARWIN_USER_TEMP_DIR` on darwin.
          '';
        };

        format = lib.mkOption {
          type = lib.types.enum [
            "yaml"
            "json"
            "binary"
            "ini"
            "dotenv"
          ];
          default = cfg.defaultSopsFormat;
          description = ''
            File format used to decrypt the sops secret.
            Binary files are written to the target file as is.
          '';
        };

        mode = lib.mkOption {
          type = lib.types.str;
          default = "0400";
          description = ''
            Permissions mode of the in octal.
          '';
        };

        sopsFile = lib.mkOption {
          type = lib.types.path;
          default = cfg.defaultSopsFile;
          defaultText = lib.literalExpression "config.sops.defaultSopsFile";
          description = ''
            Sops file the secret is loaded from.
          '';
        };
      };
    }
  );

  pathNotInStore = lib.mkOptionType {
    name = "pathNotInStore";
    description = "path not in the Nix store";
    descriptionClass = "noun";
    check = x: !lib.path.hasStorePathPrefix (/. + x);
    merge = lib.mergeEqualOption;
  };

  templates = import ./templates.nix {
    inherit
      cfg
      name
      configHome
      lib
      pkgs
      ;
  };
in
{
  options = templates.options // {
    decryptionOrder = (import ../decryption-order.nix { inherit lib; }).options.sops.decryptionOrder;
    secrets = lib.mkOption {
      type = lib.types.attrsOf secretType;
      default = { };
      description = ''
        Secrets to decrypt.
      '';
    };

    defaultSopsFile = lib.mkOption {
      type = lib.types.path;
      description = ''
        Default sops file used for all secrets.
      '';
    };

    defaultSopsFormat = lib.mkOption {
      type = lib.types.str;
      default = "yaml";
      description = ''
        Default sops format used for all secrets.
      '';
    };

    defaultSopsKey = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        Default key used to lookup in all secrets.
        This option is ignored if format is binary.
        "" means whole file.
      '';
    };

    validateSopsFiles = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Check all sops files at evaluation time.
        This requires sops files to be added to the nix store.
      '';
    };

    defaultSymlinkPath = lib.mkOption {
      type = lib.types.str;
      default =
        if name == null then
          "${configHome}/sops-nix/secrets"
        else
          "${configHome}/sops-nix/instances/${name}";
      description = ''
        Default place where the latest generation of decrypt secrets
        can be found.
      '';
    };

    defaultSecretsMountPoint = lib.mkOption {
      type = lib.types.str;
      default = if name == null then "%r/secrets.d" else "%r/sops-nix-${name}.d";
      description = ''
        Default place where generations of decrypted secrets are stored.
      '';
    };

    keepGenerations = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 1;
      description = ''
        Number of secrets generations to keep. Setting this to 0 disables pruning.
      '';
    };

    log = lib.mkOption {
      type = lib.types.listOf (
        lib.types.enum [
          "keyImport"
          "secretChanges"
        ]
      );
      default = [
        "keyImport"
        "secretChanges"
      ];
      description = "What to log";
    };

    environment = lib.mkOption {
      type = lib.types.attrsOf (lib.types.either lib.types.str lib.types.path);
      default = { };
      description = ''
        Environment variables to set before calling sops-install-secrets.

        To properly quote strings with quotes use lib.escapeShellArg.
      '';
    };

    package = lib.mkOption {
      type = lib.types.package;
      default = (pkgs.callPackage ../.. { }).sops-install-secrets;
      defaultText = lib.literalExpression "(pkgs.callPackage ../.. {}).sops-install-secrets";
      description = ''
        sops-install-secrets package to use.
      '';
    };

    age = {
      keyFile = lib.mkOption {
        type = lib.types.nullOr pathNotInStore;
        default = null;
        example = "/home/someuser/.age-key.txt";
        description = ''
          Path to age key file used for sops decryption.
        '';
      };

      plugins = lib.mkOption {
        type = lib.types.listOf lib.types.package;
        default = [ ];
        description = ''
          List of plugins to use for sops decryption.
        '';
      };

      generateKey = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Whether or not to generate the age key. If this
          option is set to false, the key must already be
          present at the specified location.
        '';
      };

      sshKeyFile = lib.mkOption {
        type = lib.types.nullOr pathNotInStore;
        default = null;
        example = "/home/someuser/.ssh/id_ed25519";
        description = ''
          Path to ssh key file that will be used by age for sops decryption.

          Unlike {option}`config.sops.age.sshKeyPaths`, this option makes use of
          the native ssh key support in age and requires no conversion.
        '';
      };

      sshKeyCmd = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = ''
          Command that outputs a (non-password protected) ssh private key that will be used by age for sops decryption.

          Uses native ssh key support in age and requires no conversion.
        '';
      };

      sshKeyPaths = lib.mkOption {
        type = lib.types.listOf lib.types.path;
        default = [ ];
        description = ''
          Paths to ssh keys added as age keys during sops description.

          These ssh keys will be converted into age keys automatically using
          ssh-to-age before they are fed to age.
        '';
      };
    };

    gnupg = {
      package = lib.mkOption {
        type = lib.types.package;
        default = pkgs.gnupg;
        defaultText = lib.literalExpression "pkgs.gnupg";
        description = ''
          The gnupg package to use for sops operations.
        '';
      };

      home = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "/home/someuser/.gnupg";
        description = ''
          Path to gnupg database directory containing the key for decrypting the sops file.
        '';
      };

      qubes-split-gpg = {
        enable = lib.mkEnableOption "Enable support for Qubes Split GPG feature: https://www.qubes-os.org/doc/split-gpg";

        domain = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "vault-gpg";
          description = ''
            It tells Qubes OS which secure Qube holds your GPG keys for isolated cryptographic operations.
          '';
        };
      };

      sshKeyPaths = lib.mkOption {
        type = lib.types.listOf lib.types.path;
        default = [ ];
        description = ''
          Path to ssh keys added as GPG keys during sops description.
          This option must be explicitly unset if <literal>config.sops.gnupg.sshKeyPaths</literal> is set.
        '';
      };
    };
    activation = {
      mode = lib.mkOption {
        type = lib.types.enum [
          "sync"
          "async"
          "manual"
        ];
        default = "sync";
        description = ''
          Whether Home Manager waits for decryption, queues it in the background
          at login and on changes, or leaves it to the user.
        '';
      };
      target = lib.mkOption {
        type = lib.types.strMatching "[a-zA-Z0-9_.@:-]+\\.target";
        default =
          if cfg.gnupg.home == null then
            "default.target"
          else if cfg.activation.mode == "async" then
            "graphical-session.target"
          else
            "graphical-session-pre.target";
        defaultText = lib.literalMD "The default user target, or the graphical session target for GnuPG.";
        description = "User systemd target that starts this instance in sync or async mode.";
      };
    };
  };

  config = lib.mkMerge [
    (lib.mkIf (name != null) {
      package = lib.mkDefault defaults.package;
      validateSopsFiles = lib.mkDefault defaults.validateSopsFiles;
      keepGenerations = lib.mkDefault defaults.keepGenerations;
      log = lib.mkDefault defaults.log;
      decryptionOrder = lib.mkDefault defaults.decryptionOrder;
      defaultSopsFormat = lib.mkDefault defaults.defaultSopsFormat;
    })
    templates.config
    {
      environment = lib.mkIf (cfg.secrets != { }) {
        SOPS_GPG_EXEC = lib.mkMerge [
          (lib.mkIf (cfg.gnupg.home != null || cfg.gnupg.sshKeyPaths != [ ]) (
            lib.mkDefault "${cfg.gnupg.package}/bin/gpg"
          ))
          (lib.mkIf cfg.gnupg.qubes-split-gpg.enable (lib.mkDefault "qubes-gpg-client-wrapper"))
        ];

        PATH =
          let
            pluginPaths = lib.makeBinPath cfg.age.plugins;
            systemPaths = lib.optionalString pkgs.stdenv.hostPlatform.isDarwin "/usr/bin:/bin:/usr/sbin:/sbin";
          in
          lib.concatStringsSep ":" (
            lib.filter (p: p != "") [
              pluginPaths
              systemPaths
            ]
          );

        QUBES_GPG_DOMAIN = lib.mkIf cfg.gnupg.qubes-split-gpg.enable (
          lib.mkDefault cfg.gnupg.qubes-split-gpg.domain
        );
      };

    }
  ];
}
