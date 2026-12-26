{ pkgs, home-manager }:
let
  fixture = ../pkgs/sops-install-secrets/test-assets/secrets.yaml;
  mkHome =
    settings:
    home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      modules = [
        ../modules/home-manager/sops.nix
        ({ config, ... }: {
          home = {
            username = "test";
            homeDirectory = "/home/test";
            stateVersion = "26.05";
            enableNixpkgsReleaseCheck = false;
          };
          sops = settings config.sops;
        })
      ];
    };
  mixed = mkHome (sops: {
    age.keyFile = "/home/test/age";
    environment.EXTRA = "default";
    decryptionOrder = [
      "age"
      "pgp"
    ];
    keepGenerations = 3;
    secrets.test_key.sopsFile = fixture;
    templates.example.content = sops.placeholder.test_key;
    instances = {
      background = {
        activation.mode = "async";
        gnupg.home = "/home/test/.gnupg";
        defaultSopsFile = fixture;
        secrets.test_key = { };
        templates.example.content = sops.instances.background.placeholder.test_key;
      };
      on-demand = {
        activation.mode = "manual";
        age.keyFile = "/home/test/other";
        secrets.test_key.sopsFile = fixture;
      };
      unused = { };
    };
  });
  only = {
    age.keyFile = "/home/test/other";
    secrets.test_key.sopsFile = fixture;
  };
  namedOnly = mkHome (_: {
    instances = { inherit only; };
  });
  rejects =
    instances:
    !(builtins.tryEval
      (mkHome (_: {
        inherit instances;
      })).activationPackage.drvPath
    ).success;
  inherit (mixed.config) sops;
  inherit (sops.instances) background;
  services = mixed.config.systemd.user.services;
in
assert sops.secrets.test_key.path == "/home/test/.config/sops-nix/secrets/test_key";
assert sops.templates.example.path != background.templates.example.path;
assert sops.placeholder.test_key != background.placeholder.test_key;
assert background.keepGenerations == 3;
assert background.decryptionOrder == sops.decryptionOrder;
assert background.age.keyFile == null;
assert !(background.environment ? EXTRA);
assert !(services ? sops-nix-unused);
assert !(namedOnly.config.systemd.user.services ? sops-nix);
assert namedOnly.config.home.activation ? sops-nix-only;
assert mixed.config.home.activation ? sops-nix;
assert !(mixed.config.home.activation ? sops-nix-background);
assert !(mixed.config.home.activation ? sops-nix-on-demand);
assert services.sops-nix-background.Install.WantedBy == [ ];
assert services.sops-nix-on-demand.Install.WantedBy == [ ];
assert services.sops-nix-background-request.Service.RemainAfterExit;
assert rejects { default = only; };
assert rejects {
  inherit only;
  nested = only // {
    defaultSymlinkPath = "/home/test/.config/sops-nix/instances/only/sub";
  };
};
assert rejects {
  job = only // {
    activation.mode = "async";
  };
  job-request = only;
};
pkgs.runCommand "home-manager-sops-instances" { } ''
  units=${mixed.activationPackage}/home-files/.config/systemd/user
  test -f "$units/sops-nix-on-demand.service"
  test -f "$units/graphical-session.target.wants/sops-nix-background-request.service"
  grep -q -- '--no-block restart sops-nix-background.service' "$units/sops-nix-background-request.service"
  test -f ${namedOnly.activationPackage}/home-files/.config/systemd/user/default.target.wants/sops-nix-only.service
  touch "$out"
''
