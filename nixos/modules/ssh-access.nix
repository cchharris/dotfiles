# Which of my machines may SSH into this host, by name.
#
# Every client machine has its own key, generated inside 1Password ("SSH - <name>",
# Personal vault), so one lost machine can be revoked without touching the others.
# A new machine gets a line in `clientKeys`. nas.nix still lists its keys itself.
{ config, lib, ... }:

let
  cfg = config.cchharris.nixos.sshAccess;

  clientKeys = {
    razer-blade = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAOfqp7e+ZAPS7GjuLF7el6JMYIHLD3eLYz+HYG+PQaF";
    hobbynix = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBf0rftj3rBkAvJSi9KYpb2k2VViVhE5D1e/XtD/BhS6";
    mainrig = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIE3BMqXSKAqbTD6RkRxSf69hOvIde5aLuTSbncqlWBjj"; # "SSH - chris-home-desk"
  };
in {
  options.cchharris.nixos.sshAccess = {
    enable = lib.mkEnableOption "SSH logins from my other machines, and none for root";

    clients = lib.mkOption {
      type = lib.types.listOf (lib.types.enum (lib.attrNames clientKeys));
      default = [ ];
      example = [ "razer-blade" ];
      description = "Machines whose key may log in as cchharris.";
    };

    keysOnly = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Refuse password logins. Test a key login first.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.openssh.settings = {
      PermitRootLogin = "no";
    } // lib.optionalAttrs cfg.keysOnly {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
    users.users.cchharris.openssh.authorizedKeys.keys = map (c: clientKeys.${c}) cfg.clients;
  };
}
