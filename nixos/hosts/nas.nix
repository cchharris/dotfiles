# NAS host configuration
#
# Platform: ASRock Rack X570D4U-2L2T + Ryzen 5 5600G + 32GB DDR4 non-ECC.
# Drives (installed): 3x 8TB Seagate IronWolf ST8000VN004 + 1x 8TB Seagate
# BarraCuda Pro ST8000DM0004 (CMR) + 2x 4TB (WD40EFRX, ST4000VN000) + 256GB
# WD SN740 M.2 NVMe boot SSD. The 2TB backup drive is not connected yet.
# Pool "tank" — 3 mirrors striped for capacity + IOPS scaling:
#   mirror(8TB-new, 8TB-new) + mirror(8TB-existing, 8TB-new) +
#   mirror(4TB-existing, 4TB-existing) = 20TB usable
# Pool "backup" — repurposed spare 2TB, single drive (no redundancy needed —
# it's already a copy of redundant primary data), scoped to only
# tank/k8s + tank/vault + tank/data via zfs send (NOT tank/media — deliberately
# not backed up). Cloud backup (separate, outside NixOS config) covers
# tank/k8s + tank/vault offsite, for the site-disaster case a local drive can't
# (tank/data is local-backup only unless you add it there too). Watch the size:
# the combined datasets must fit on the single 2TB backup drive.
# Spares held in reserve, not installed: 1x2TB, 1x1TB HDD, 1x1TB SSD.
# Port budget: 6 (tank) + 1 (backup) = 7 of 7 SATA ports used, 0 free — any
# further growth needs a SATA HBA card in the board's PCIe x1 slot.
# Boot: 256GB M.2 NVMe SSD, plain ext4, off the ZFS pool entirely. Deliberately
# NOT SATA — the X570D4U-2L2T's M.2 slots don't share lanes with any SATA
# port (per the manual), so boot doesn't cost a SATA port at all.
#
# TEMPLATE — finish this after the physical install:
#   1. DONE: box POSTs with the 5600G (BIOS P1.40, BMC 1.20.00). BMC web
#      UI is on the dedicated IPMI LAN port.
#   2. DONE: hardware/nas.nix holds the real disk UUIDs.
#   3. Create the pools (fill in real /dev/disk/by-id paths once drives are
#      connected — run `ls -la /dev/disk/by-id/` to get them):
#        # Compression everywhere: set on the pool root (-O) so every dataset
#        # inherits it. If the pool already exists: `zfs set compression=zstd tank`
#        # (only affects data written afterwards).
#        zpool create -o ashift=12 -O compression=zstd tank \
#          mirror /dev/disk/by-id/<8tb-new-1> /dev/disk/by-id/<8tb-new-2> \
#          mirror /dev/disk/by-id/<8tb-existing> /dev/disk/by-id/<8tb-new-3> \
#          mirror /dev/disk/by-id/<4tb-1> /dev/disk/by-id/<4tb-2>
#        # tank/k8s is deliberately UNENCRYPTED: an encrypted dataset would
#        # stay locked after any reboot/power loss and hang every PVC on it.
#        # Keep network-critical apps (Pi-hole, ingress, cert-manager) on
#        # node-local storage, not here; only deferrable apps go on tank/k8s.
#        zfs create -o mountpoint=/tank/k8s tank/k8s
#        # tank/data: general-purpose plain storage, shared over Samba. Not
#        # encrypted (put private material on tank/vault). Included in the
#        # local backup pool's zfs send scope (see backup notes below).
#        zfs create -o mountpoint=/tank/data tank/data
#        chown cchharris:users /tank/data   # so the Samba user can write
#        # tank/media is NOT created yet (deferred). When you want it:
#        #   zfs create -o recordsize=1M -o mountpoint=/tank/media tank/media
#        # then re-add the `media` Samba share below.
#        zfs create -o encryption=aes-256-gcm -o keyformat=passphrase \
#          -o keylocation=prompt -o canmount=noauto -o mountpoint=/tank/vault \
#          tank/vault
#        zpool create -o ashift=12 -O compression=zstd backup /dev/disk/by-id/<2tb-spare>
#      (one dataset per client concern is easier to manage than one giant
#      dataset; tank/k8s, tank/vault and tank/data get zfs send'd to backup —
#      set up a periodic `zfs send -R -i` cron/systemd timer for just those
#      three once the pool exists; tank/media is intentionally excluded.
#      tank/vault is encrypted: send it raw (`zfs send -w`) so it lands on the
#      backup pool still encrypted and the key isn't needed there)
#      For tank/vault's passphrase: use a long, high-entropy one (a random
#      25+ character password-manager string, or several random Diceware
#      words) — see nixos/modules/zfs-vault.nix for why this matters (ZFS's
#      PBKDF2 key derivation is weaker than VeraCrypt's Argon2id, so the
#      passphrase itself has to carry the margin). canmount=noauto keeps it
#      locked at boot; `vault unlock`/`vault lock` manage it after that.
#      Before trusting the reused 4TB pair or existing 8TB with live data,
#      check their SMART health first (smartd is already enabled below) —
#      they're not new.
#   4. Fill in nfs.exports / samba.shares below to match.
#   5. In BIOS/UEFI: set "Restore on AC Power Loss" -> Power On. NixOS can't
#      configure this — it's firmware.
{ config, lib, pkgs, ... }:

let
  # The onboard port the LAN cable is in — the one that has 192.168.1.20 today.
  # Find it with `ip -br link` (the one with MAC 9c:6b:00:d7:65:56).
  lanUplink = "enp36s0f1";
in
{
  networking.hostName = "nas";

  # LAN bridge: the NAS's own address moves onto br0 so the Talos CI VM
  # (talos-vm.nix) can sit on the LAN beside it with its own address. Still
  # DHCP: br0 carries the uplink's MAC, so the router's reservation keeps
  # handing out .20 (homelab NETWORK.md: fixed addresses are reservations).
  # NetworkManager is off: a headless box has no use for it, and it would try to
  # take the uplink back out of the bridge.
  # If this ever takes the box off the network: IPMI console (192.168.1.21),
  # reboot and pick the previous generation in the boot menu.
  assertions = [{
    assertion = lanUplink != "CHANGEME";
    message = "nas.nix: set lanUplink to the NIC name from `ip -br link`.";
  }];
  networking.networkmanager.enable = lib.mkForce false;
  networking.useDHCP = false;
  networking.bridges.br0.interfaces = [ lanUplink ];
  networking.interfaces.br0 = {
    # The uplink's MAC — keeps the DHCP reservation, and stops the bridge
    # changing MAC when the VM's tap joins it.
    macAddress = "9c:6b:00:d7:65:56";
    useDHCP = true;
  };

  # No ARP conflict detection on br0: dhcpcd sees the host's own ARP traffic
  # (from br0's MAC, and the tap's) as another machine claiming the address,
  # declines every lease and retries forever. Each retry drops the default
  # route and DNS. The router's reservation already keeps .20 unique.
  networking.dhcpcd.extraConfig = ''
    interface br0
    noarp
  '';

  # The pools are created by hand, so NixOS doesn't know about them — without
  # this they are NOT imported at boot (datasets, exports and the vault all
  # vanish after a reboot). Add "backup" here once that pool exists.
  boot.zfs.extraPools = [ "tank" ];

  # Importing the pool makes NixOS ask for every encrypted dataset's passphrase
  # at boot and block the boot until it is typed on the console. tank/vault must
  # stay locked until `vault unlock`, so never prompt at boot.
  boot.zfs.requestEncryptionCredentials = false;

  # Login shell for cchharris; the shell/nvim config comes from home-manager
  # (home/nas.nix). The `update` alias uses `nh os boot`, `hm` uses `switch`.
  programs.zsh.enable = true;
  users.users.cchharris.shell = pkgs.zsh;

  # Keep the user manager running with nobody logged in, so herdr-core's
  # `hc serve` (a transient user unit) and its terminals survive SSH logouts.
  # The Herdr app's remote setup asks for this with `loginctl enable-linger`.
  users.users.cchharris.linger = true;

  # Randomly generated ahead of install — doesn't need to match
  # /etc/machine-id, just needs to be unique across the fleet.
  networking.hostId = "6ad40947";

  cchharris.nixos = {
    zfs.enable = true;
    smartd.enable = true;
    lancache.enable = true;  # Steam/game download cache; needs the tank/lancache dataset (see modules/lancache.nix)
    nixCache.enable = true;  # ncps: local cache in front of cache.nixos.org (port 8501)
    monitoring.enable = true;  # Prometheus exporters (scraped by the cluster) + Scrutiny
    tailscale.enable = true;  # own tailnet identity — reachable without depending on the k8s cluster's Tailscale operator
    fail2ban.enable = true;

    # x86_64 Talos worker for GitHub Actions runners (homelab cluster/actions-runners).
    # 8 of the 5600G's 12 threads and 12 of 32 GB, leaving the rest to ZFS,
    # LanCache and ncps. The MAC must match the homelab talconfig deviceSelector.
    talosVm = {
      enable = true;
      macAddress = "52:54:00:c1:00:35";
    };

    # NFS is off: nothing mounts it (the cluster still uses local-path). When a
    # provisioner needs /tank/k8s, export it to the cluster node addresses only,
    # not the whole LAN (nas-ci runs CI jobs), and never export /tank/vault:
    # NFS has no user login, so an unlocked vault would be open to any host
    # allowed to mount it. Use the Samba share for the vault.

    samba = {
      enable = true;
      shares = {
        # media share deferred until tank/media exists (see pool notes above).
        data = {
          path = "/tank/data";
          browseable = "yes";
          "read only" = "no";
          "guest ok" = "no";
          "valid users" = "cchharris";
        };
        vault = {
          path = "/tank/vault";
          browseable = "yes";
          "read only" = "no";
          "guest ok" = "no";
          "valid users" = "cchharris";
          # While the vault is locked, /tank/vault is a bare directory on the
          # unencrypted pool: refuse connections then, so no client (mainrig's
          # automount) writes there.
          "root preexec" = "${pkgs.util-linux}/bin/mountpoint -q /tank/vault";
          "root preexec close" = "yes";
        };
      };
    };

    zfsVault = {
      enable = true;
      webService.enable = true;
    };

    vaultDownloader = {
      enable = true;  # aria2 + AriaNg into tank/vault; runs only while the vault is unlocked (tailscale0 only)
      service.enable = true;  # vault-dl: link API for pasted links (tailscale0 only)
      # Downloads only through the VPN: aria2 and Mega don't start until its config
      # and credentials are in /var/lib/vault-dl/vpn (see vault-downloader.nix).
      vpn = {
        enable = true;
        externalInterface = "br0";
      };
    };
  };

  # Force-reboot if the kernel hangs (no monitor/keyboard on this box to
  # notice otherwise). Combined with the BIOS "restore on AC power loss"
  # setting, covers both "OS wedged" and "power cycled" self-healing —
  # neither depends on the ZFS data pool being unlocked.
  systemd.settings.Manager = {
    RuntimeWatchdogSec = "30s";
    RebootWatchdogSec = "5min";
  };

  # Enhanced SSH security (mirrors hobbynix — this box is a remote-access target)
  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      AllowUsers = [ "cchharris" ];
      # Keys only (below). fail2ban ignores the LAN and tailnet, so a password
      # prompt there could be guessed without limit.
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };

  # Never ban the LAN or the tailnet — a few bad logins from a trusted client
  # (wrong user, too many agent keys offered) otherwise lock it out of SSH.
  # The NixOS default ignoreIP (localhost) is kept; this list is appended.
  services.fail2ban.ignoreIP = [ "192.168.1.0/24" "100.64.0.0/10" ];

  # No home-manager on this host to deploy a key the way razer-blade/hobbynix
  # do, and cchharris has no password here either — without these, there is
  # no way to log in at all. One dedicated key per client machine (not the
  # itszuvalex@gmail.com GitHub key) so either box can be revoked on its own
  # if it's ever lost or compromised, without affecting the other. Both
  # generated directly inside 1Password ("SSH - razer-blade" / "SSH -
  # hobbynix", Personal vault) — private key material never touched disk.
  users.users.cchharris.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAOfqp7e+ZAPS7GjuLF7el6JMYIHLD3eLYz+HYG+PQaF" # razer-blade
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBf0rftj3rBkAvJSi9KYpb2k2VViVhE5D1e/XtD/BhS6" # hobbynix
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIE3BMqXSKAqbTD6RkRxSf69hOvIde5aLuTSbncqlWBjj" # mainrig ("SSH - chris-home-desk")
  ];

  # VeraCrypt CLI: open uploaded .hc volumes on the box and copy their contents
  # straight into the ZFS vault, instead of pulling them across the network a
  # second time. Headless — use `sudo veracrypt --text --mount <file> <dir>`.
  environment.systemPackages = with pkgs; [
    veracrypt

    # 1Password CLI. The desktop app (and its SSH agent) needs a GUI, so on this
    # headless box git access comes from either `ssh -A` (agent forwarding from
    # a machine that has 1Password) or `git-key` below (service account).
    _1password-cli

    # Ghostty terminfo, so SSH from a Ghostty terminal (TERM=xterm-ghostty) gets
    # working line editing instead of autosuggestions printed as literal text.
    ghostty.terminfo

    # Admin tools installed on the box, not fetched with nix shell when needed:
    # when the network is what broke, nix shell cannot download anything.
    tmux python3 jq sqlite file unzip
    tcpdump ethtool mtr iperf3 lsof   # network debugging
    ncdu iotop-c pv mbuffer nvme-cli  # storage, zfs send/recv
    ipmitool lm_sensors               # BMC and board sensors

    # `git-key git -C ~/dotfiles pull` — runs a command with the git deploy key
    # loaded into a throwaway ssh-agent, fetched from 1Password at run time.
    # The private key never touches disk; the agent is killed when the command
    # ends. One-time setup (see the notes next to this block):
    #   - create a 1Password service account with READ access to the vault
    #   - put its token in ~/.config/op/service-account-token (chmod 600)
    #   - store a read-only GitHub deploy key in the vault as an SSH Key item
    (writeShellApplication {
      name = "git-key";
      runtimeInputs = [ openssh _1password-cli ];
      text = ''
        if [ "$#" -eq 0 ]; then
          echo "usage: git-key <command...>   e.g. git-key git -C ~/dotfiles pull" >&2
          exit 1
        fi
        tokenfile="''${OP_TOKEN_FILE:-$HOME/.config/op/service-account-token}"
        ref="''${OP_GIT_KEY_REF:-op://Homelab/nas-git-deploy-key/private key?ssh-format=openssh}"
        if [ ! -r "$tokenfile" ]; then
          echo "git-key: no service account token at $tokenfile" >&2
          exit 1
        fi
        OP_SERVICE_ACCOUNT_TOKEN="$(cat "$tokenfile")"
        export OP_SERVICE_ACCOUNT_TOKEN
        eval "$(ssh-agent -s)" >/dev/null
        trap 'ssh-agent -k >/dev/null' EXIT
        op read "$ref" | ssh-add - >/dev/null
        "$@"
      '';
    })
  ];

  system.stateVersion = "25.11";
}
