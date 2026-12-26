{
  cfg,
  name,
  configHome,
  pkgs,
  lib,
}:
let
  inherit (lib)
    mkOption
    mkDefault
    mapAttrs
    types
    ;
  symlinkPath = if name == null then "${configHome}/sops-nix/secrets" else cfg.defaultSymlinkPath;
  placeholderId =
    key:
    if name == null then
      key
    else
      builtins.toJSON [
        name
        key
      ];
in
{
  options = {
    templates = mkOption {
      description = "Templates for secret files";
      type = types.attrsOf (
        types.submodule (
          { config, ... }:
          {
            options = {
              name = mkOption {
                type = types.singleLineStr;
                default = config._module.args.name;
                description = ''
                  Name of the file used in /run/secrets/rendered
                '';
              };
              path = mkOption {
                description = "Path where the rendered file will be placed";
                type = types.singleLineStr;
                # Keep this in sync with `RenderedSubdir` in `pkgs/sops-install-secrets/main.go`
                default = "${symlinkPath}/rendered/${config.name}";
              };
              content = mkOption {
                type = types.lines;
                default = "";
                description = ''
                  Content of the file
                '';
              };
              mode = mkOption {
                type = types.singleLineStr;
                default = "0400";
                description = ''
                  Permissions mode of the rendered secret file in octal.
                '';
              };
              file = mkOption {
                type = types.path;
                default = pkgs.writeText config.name config.content;
                defaultText = lib.literalExpression "pkgs.writeText config.name config.content";
                example = "./configuration-template.conf";
                description = ''
                  File used as the template. When this value is specified, `sops.templates.<name>.content` is ignored.
                '';
              };
            };
          }
        )
      );
      default = { };
    };
    placeholder = mkOption {
      type = types.attrsOf (
        types.mkOptionType {
          name = "coercibleToString";
          description = "value that can be coerced to string";
          check = lib.strings.isConvertibleWithToString;
          merge = lib.mergeEqualOption;
        }
      );
      default = { };
      visible = false;
    };
  };

  config = lib.mkIf (cfg.templates != { }) {
    placeholder = mapAttrs (
      key: _: mkDefault "<SOPS:${builtins.hashString "sha256" (placeholderId key)}:PLACEHOLDER>"
    ) cfg.secrets;
  };
}
