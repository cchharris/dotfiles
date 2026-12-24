# aria2 download daemon (magnet/.torrent/HTTP/FTP) that stores into the ZFS
# vault, with the AriaNg web UI. Built on its own unit instead of
# services.aria2 because that module's tmpfiles rule would create the download
# directory on the bare mountpoint at boot, while the vault is still locked.
#
# aria2-vault.service is never started at boot: zfs-vault's `vault unlock`
# starts it and `vault lock` stops it (managedUnits), and
# ConditionPathIsMountPoint stops a manual start while the vault is locked.
# Both ports are only open on tailscale0.
#
# One-time: the RPC secret is generated on first start into
# /var/lib/aria2-vault/rpc-secret (root-only). Read it with
# `sudo cat /var/lib/aria2-vault/rpc-secret` and paste it into AriaNg →
# Settings → RPC → aria2 RPC Secret Token.
#
# vault-dl (service.enable): a small HTTP API on tailscale0 that takes a link and
# picks aria2 (magnet, .torrent, http) or megadl (mega.nz) for it, and runs ClamAV
# scans of vault files on request (clamd + freshclam are enabled with it). See vault-dl.py.
# The token is generated on first start: `sudo cat /var/lib/vault-dl/token`.
#
# VPN (vpn.enable): aria2, Mega downloads and nothing else run in their own network
# namespace whose only way out is an OpenVPN tunnel. Until the tunnel is up the
# namespace can reach the VPN servers and nothing else, so a dropped tunnel stops
# downloads instead of leaking them. The rest of the NAS is unaffected. One-time,
# from the VPN provider's manual-configuration page (an .ovpn file and the
# username/password it issues for it), as root:
#   install -d -m700 /var/lib/vault-dl/vpn
#   install -m600 <file>.ovpn /var/lib/vault-dl/vpn/vpn.ovpn
#   printf '%s\n%s\n' USER PASS | install -m600 /dev/stdin /var/lib/vault-dl/vpn/auth.txt
# Check it: sudo ip netns exec vaultdl curl -s https://ifconfig.me
{ config, lib, pkgs, ... }:

let
  cfg = config.cchharris.nixos.vaultDownloader;
  vault = config.cchharris.nixos.zfsVault;
  mountPoint = "/tank/vault";
  downloadDir = "${mountPoint}/${cfg.subdir}";
  stateDir = "/var/lib/aria2-vault";
  user = "aria2vault";

  vpn = cfg.vpn;
  netns = "vaultdl";
  hostAddr = "10.200.0.1";
  nsAddr = "10.200.0.2";
  runDir = "/run/vault-dl";
  resolvConf = "${runDir}/resolv.conf";
  dlState = "/var/lib/vault-dl";
  vpnUnit = "vault-dl-vpn.service";
  ip = "${pkgs.iproute2}/bin/ip";

  # Runs a unit inside the download namespace, with the tunnel's DNS servers.
  inNetns = lib.optionalAttrs vpn.enable {
    NetworkNamespacePath = "/run/netns/${netns}";
    BindReadOnlyPaths = [ "${resolvConf}:/etc/resolv.conf" ];
  };

  # Creates the namespace and its veth link to the host, and writes the OpenVPN
  # config with its `remote` names resolved here, on the host: the namespace has no
  # DNS of its own until the tunnel is up. Each server address gets a route out
  # through the host; nothing else does.
  netnsUp = pkgs.writeShellScript "vault-dl-netns-up" ''
    set -euo pipefail
    PATH=${lib.makeBinPath [ pkgs.iproute2 pkgs.coreutils pkgs.gawk pkgs.getent pkgs.procps ]}
    [ -e /run/netns/${netns} ] || ip netns add ${netns}
    if ! ip link show vdl-host >/dev/null 2>&1; then
      ip link add vdl-host type veth peer name vdl-ns
      ip link set vdl-ns netns ${netns}
    fi
    ip addr replace ${hostAddr}/30 dev vdl-host
    ip link set vdl-host up
    ip -n ${netns} addr replace ${nsAddr}/30 dev vdl-ns
    ip -n ${netns} link set vdl-ns up
    ip -n ${netns} link set lo up
    ip netns exec ${netns} sysctl -qw net.ipv6.conf.all.disable_ipv6=1
    # Forget server routes from a previous start (the addresses may have changed).
    ip -n ${netns} route show | awk '/via ${hostAddr}/ { print $1 }' | while read -r dst; do
      ip -n ${netns} route del "$dst" via ${hostAddr}
    done

    install -d -m755 ${runDir}
    # Until the tunnel says otherwise, names don't resolve in the namespace at all.
    [ -e ${resolvConf} ] || echo "nameserver 127.0.0.1" > ${resolvConf}
    out=${runDir}/vpn.ovpn
    umask 077
    : > "$out"
    n=0
    while IFS= read -r line || [ -n "$line" ]; do
      line=''${line%$'\r'}
      case "$line" in
        remote\ *)
          read -r _ host port proto _ <<< "$line"
          for a in $(getent ahostsv4 "$host" | awk '{ print $1 }' | sort -u); do
            echo "remote $a ''${port:-} ''${proto:-}" >> "$out"
            ip -n ${netns} route replace "$a/32" via ${hostAddr}
            n=$((n + 1))
          done
          ;;
        # Provider configs (ExpressVPN's included) are written for older OpenVPN:
        # ns-cert-type is gone since 2.5, and route-method is Windows-only.
        "ns-cert-type server"*) echo "remote-cert-tls server" >> "$out" ;;
        route-method\ *) ;;
        tls-groups\ *) has_groups=1; printf '%s\n' "$line" >> "$out" ;;
        *) printf '%s\n' "$line" >> "$out" ;;
      esac
    done < ${vpn.configFile}
    # OpenSSL 3.5 adds a post-quantum key share that makes the TLS hello too big for
    # some VPN servers: they never answer it and the handshake times out.
    [ -n "''${has_groups:-}" ] || echo "tls-groups X25519:secp256r1:secp384r1" >> "$out"
    if [ "$n" = 0 ]; then
      echo "no VPN server address resolved from ${vpn.configFile}" >&2
      exit 1
    fi
  '';

  netnsDown = pkgs.writeShellScript "vault-dl-netns-down" ''
    ${ip} link del vdl-host 2>/dev/null || true
    ${ip} netns del ${netns} 2>/dev/null || true
  '';

  # OpenVPN --up: the DNS servers the VPN pushes become the namespace's resolv.conf.
  # Written in place: services bind-mount the file, and a rename would leave them
  # with the old one. OpenVPN runs it with no PATH, so shell builtins only; a
  # failing --up script makes OpenVPN exit.
  vpnUp = pkgs.writeShellScript "vault-dl-vpn-up" ''
    dns=""
    i=1
    while :; do
      eval "opt=\''${foreign_option_$i:-}"
      [ -z "$opt" ] && break
      case "$opt" in
        "dhcp-option DNS "*) dns="$dns"$'\n'"nameserver ''${opt#dhcp-option DNS }" ;;
      esac
      i=$((i + 1))
    done
    # Nothing pushed: a public resolver, reached through the tunnel.
    [ -n "$dns" ] || dns="nameserver 1.1.1.1"
    printf '%s\n' "''${dns#$'\n'}" > ${resolvConf}
  '';
  vpnDown = pkgs.writeShellScript "vault-dl-vpn-down" ''
    echo "nameserver 127.0.0.1" > ${resolvConf}
  '';

  dlConfig = builtins.toJSON {
    vault = mountPoint;
    stateDir = dlState;
    inherit user;
    port = cfg.service.port;
    aria2Rpc = "http://${if vpn.enable then nsAddr else "127.0.0.1"}:${toString cfg.rpcPort}/jsonrpc";
    aria2SecretFile = "${stateDir}/rpc-secret";
    netns = if vpn.enable then netns else null;
    inherit resolvConf vpnUnit;
    megaPath = lib.makeBinPath [ pkgs.megatools pkgs.coreutils pkgs.bash ];
    # --fdpass: clamd reads through descriptors vault-dl (root) opens, so it needs no
    # access to the vault. --multiscan scans a folder's files in parallel.
    scanCommand = [
      "${config.services.clamav.package}/bin/clamdscan"
      "--fdpass"
      "--multiscan"
      "--infected"
      "--no-summary"
      "--stdout"
    ];
  };
  vaultDl = pkgs.writers.writePython3 "vault-dl" { flakeIgnore = [ "E501" ]; } (builtins.readFile ./vault-dl.py);

  baseConf = pkgs.writeText "aria2-vault-base.conf" ''
    dir=${downloadDir}
    enable-rpc=true
    rpc-listen-all=true
    rpc-listen-port=${toString cfg.rpcPort}
    # AriaNg is served from another port, so the browser's RPC calls are
    # cross-origin. The RPC secret and the tailscale0-only firewall are the
    # access control.
    rpc-allow-origin-all=true
    input-file=${stateDir}/session
    save-session=${stateDir}/session
    save-session-interval=60
    continue=true
    max-concurrent-downloads=5
    split=8
    max-connection-per-server=8
    # Not a seeder: stop uploading as soon as a torrent finishes.
    seed-ratio=0.0
    seed-time=0
    # ZFS is copy-on-write; preallocating buys nothing.
    file-allocation=none
    enable-dht=true
    bt-save-metadata=true
  '';
  # aria2 can't fetch Mega links (they're client-side encrypted), so
  # `vault-mega <link>...` runs megatools' megadl as a transient unit in
  # mega-dl.slice. The slice is in zfsVault.managedUnits, so `vault lock`
  # stops any running Mega download before unmounting, like aria2.
  vaultMega = pkgs.writeShellScriptBin "vault-mega" ''
    set -euo pipefail
    if [ $# -lt 1 ]; then
      echo "usage: vault-mega <mega.nz link>..." >&2
      exit 1
    fi
    if [ "$(id -u)" != 0 ]; then
      exec sudo "$0" "$@"
    fi
    if ! ${pkgs.util-linux}/bin/mountpoint -q ${mountPoint}; then
      echo "${mountPoint} is locked — run 'vault unlock' first." >&2
      exit 1
    fi
    ${pkgs.coreutils}/bin/install -d -o ${user} -g ${user} -m 2775 ${downloadDir}
    for link in "$@"; do
      # Shells turn a pasted '#' into '\#'; megadl needs the plain link.
      link="''${link//\\/}"
      case "$link" in
        *'#'*) ;;
        *) echo "Skipping '$link': no '#key' part. Quote the whole link: vault-mega 'https://mega.nz/file/ID#KEY'" >&2; continue ;;
      esac
      unit="mega-dl-$(${pkgs.coreutils}/bin/date +%s)-$RANDOM"
      ${pkgs.systemd}/bin/systemd-run --quiet --collect --unit="$unit" --slice=mega-dl.slice \
        --uid=${user} --gid=${user} \
        --property=UMask=0002 --property=ProtectSystem=strict \
        --property=ReadWritePaths=${mountPoint} --property=PrivateTmp=yes \
        --property=NoNewPrivileges=yes \
        ${lib.optionalString vpn.enable ''--property=NetworkNamespacePath=/run/netns/${netns} --property=BindReadOnlyPaths=${resolvConf}:/etc/resolv.conf --property=BindsTo=${vpnUnit} --property=After=${vpnUnit} \''}
        --setenv=XDG_CACHE_HOME=/tmp \
        ${pkgs.megatools}/bin/megadl --no-progress --path ${downloadDir} "$link"
      echo "Started $unit → ${downloadDir}   (follow: journalctl -u $unit -f)"
    done
  '';
in
{
  options.cchharris.nixos.vaultDownloader = {
    enable = lib.mkEnableOption "aria2 downloader that stores into the ZFS vault (needs zfsVault)";

    subdir = lib.mkOption {
      type = lib.types.str;
      default = "downloads";
      description = "Directory inside the vault that downloads are written to.";
    };

    rpcPort = lib.mkOption {
      type = lib.types.port;
      default = 6800;
      description = "aria2 JSON-RPC port. Only opened on tailscale0.";
    };

    webPort = lib.mkOption {
      type = lib.types.port;
      default = 6880;
      description = "AriaNg web UI port. Only opened on tailscale0.";
    };

    service = {
      enable = lib.mkEnableOption "vault-dl, the link-download and virus-scan API (tailscale0 only), with ClamAV";
      port = lib.mkOption {
        type = lib.types.port;
        default = 6890;
      };
    };

    vpn = {
      enable = lib.mkEnableOption "running the downloads in a network namespace whose only way out is an OpenVPN tunnel";
      configFile = lib.mkOption {
        type = lib.types.str;
        default = "${dlState}/vpn/vpn.ovpn";
        description = "The provider's OpenVPN config. Not in the repo.";
      };
      authFile = lib.mkOption {
        type = lib.types.str;
        default = "${dlState}/vpn/auth.txt";
        description = "Username and password on two lines. Not in the repo.";
      };
      externalInterface = lib.mkOption {
        type = lib.types.str;
        example = "br0";
        description = "The host's LAN interface: the namespace reaches the VPN servers through it (NAT).";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [{
      assertion = vault.enable;
      message = "cchharris.nixos.vaultDownloader needs cchharris.nixos.zfsVault.enable.";
    }];

    users.users.${user} = {
      isSystemUser = true;
      group = user;
      description = "aria2 downloader that writes into the vault";
    };
    users.groups.${user} = { };
    # Downloads are group-writable and setgid, so the login user can manage
    # (and the Samba share, which runs as cchharris, can delete) them.
    users.users.cchharris.extraGroups = [ user ];

    cchharris.nixos.zfsVault.managedUnits =
      [ "aria2-vault.service" "mega-dl.slice" ] ++ lib.optional vpn.enable vpnUnit;

    environment.systemPackages = [ vaultMega ];
    systemd.slices.mega-dl.description = "Mega downloads into the vault (stopped by vault lock)";

    systemd.services.aria2-vault-secret = {
      description = "Generate the aria2 RPC secret on first use";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        StateDirectory = "aria2-vault";
        StateDirectoryMode = "0750";
      };
      script = ''
        f=${stateDir}/rpc-secret
        if [ ! -s "$f" ]; then
          umask 077
          ${pkgs.openssl}/bin/openssl rand -hex 24 > "$f"
        fi
        chmod 600 "$f"
      '';
    };

    systemd.services.aria2-vault = {
      description = "aria2 downloader writing into ${mountPoint}";
      # No wantedBy: `vault unlock` starts this, `vault lock` stops it.
      after = [ "network-online.target" "aria2-vault-secret.service" ] ++ lib.optional vpn.enable vpnUnit;
      wants = [ "network-online.target" ];
      requires = [ "aria2-vault-secret.service" ];
      # With the VPN on, aria2 stops whenever the tunnel does.
      bindsTo = lib.optional vpn.enable vpnUnit;
      unitConfig.ConditionPathIsMountPoint = mountPoint;
      serviceConfig = {
        User = user;
        Group = user;
        UMask = "0002";
        StateDirectory = "aria2-vault";
        RuntimeDirectory = "aria2-vault";
        LoadCredential = "rpc-secret:${stateDir}/rpc-secret";
        # "+" runs as root: the vault root belongs to cchharris, so the
        # service user needs its own writable subdirectory (setgid, group-rw).
        ExecStartPre = [
          "+${pkgs.coreutils}/bin/install -d -o ${user} -g ${user} -m 2775 ${downloadDir}"
          (pkgs.writeShellScript "aria2-vault-conf" ''
            set -eu
            touch ${stateDir}/session
            cp ${baseConf} "$RUNTIME_DIRECTORY/aria2.conf"
            chmod 600 "$RUNTIME_DIRECTORY/aria2.conf"
            echo "rpc-secret=$(cat "$CREDENTIALS_DIRECTORY/rpc-secret")" >> "$RUNTIME_DIRECTORY/aria2.conf"
          '')
        ];
        ExecStart = "${pkgs.aria2}/bin/aria2c --conf-path=%t/aria2-vault/aria2.conf";
        Restart = "on-failure";
        RestartSec = "10s";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        ReadWritePaths = [ mountPoint stateDir ];
      } // inNetns;
    };

    # Static AriaNg files only — no vault data — so this is safe to run
    # whether or not the vault is unlocked.
    systemd.services.aria2-vault-ui = {
      description = "AriaNg web UI for aria2-vault";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];
      serviceConfig = {
        ExecStart = "${pkgs.python3}/bin/python3 -m http.server ${toString cfg.webPort} --directory ${pkgs.ariang}/share/ariang";
        DynamicUser = true;
        Restart = "on-failure";
      };
    };

    networking.firewall.interfaces.tailscale0.allowedTCPPorts =
      [ cfg.rpcPort cfg.webPort ] ++ lib.optional cfg.service.enable cfg.service.port;

    # ClamAV for vault-dl's /scans: clamd keeps the signatures in memory (about
    # 1.5 GB), freshclam updates them (over the normal network, not the VPN: it only
    # fetches signatures).
    services.clamav = lib.mkIf cfg.service.enable {
      daemon = {
        enable = true;
        settings = {
          # Games are big. Files and archives past these limits are only partly
          # scanned (clamd's defaults are 100 MB per file, 400 MB per scan).
          MaxFileSize = "2000M";
          MaxScanSize = "4000M";
          MaxFiles = 100000;
        };
      };
      updater.enable = true;
    };

    systemd.services.vault-dl = lib.mkIf cfg.service.enable {
      description = "vault-dl: link downloads and virus scans in the vault (tailscale0 only)";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" "clamav-daemon.service" ];
      wants = [ "clamav-daemon.service" ];
      environment.VAULT_DL_CONFIG = dlConfig;
      # mountpoint, systemd-run/systemctl, chown
      path = [ pkgs.util-linux pkgs.systemd pkgs.coreutils ];
      serviceConfig = {
        # Root: it starts Mega downloads as transient units and hands new folders
        # to the download user.
        ExecStartPre = pkgs.writeShellScript "vault-dl-token" ''
          install -d -m700 ${dlState}
          [ -s ${dlState}/token ] || (umask 077; ${pkgs.openssl}/bin/openssl rand -hex 24 > ${dlState}/token)
        '';
        ExecStart = vaultDl;
        Restart = "on-failure";
        RestartSec = "5s";
        ProtectHome = true;
        PrivateTmp = true;
      };
    };

    # -- the download namespace and its tunnel ------------------------------------
    networking.nat = lib.mkIf vpn.enable {
      enable = true;
      internalInterfaces = [ "vdl-host" ];
      inherit (vpn) externalInterface;
    };

    systemd.services.vault-dl-netns = lib.mkIf vpn.enable {
      description = "Network namespace for vault downloads";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      unitConfig.ConditionPathExists = vpn.configFile;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = netnsUp;
        ExecStop = netnsDown;
      };
    };

    systemd.services.vault-dl-vpn = lib.mkIf vpn.enable {
      description = "OpenVPN tunnel for vault downloads (namespace ${netns})";
      bindsTo = [ "vault-dl-netns.service" ];
      after = [ "vault-dl-netns.service" ];
      unitConfig.ConditionPathExists = [ vpn.configFile vpn.authFile ];
      serviceConfig = {
        Type = "notify";
        NetworkNamespacePath = "/run/netns/${netns}";
        ExecStart = lib.concatStringsSep " " [
          "${pkgs.openvpn}/bin/openvpn"
          "--config ${runDir}/vpn.ovpn"
          "--auth-user-pass ${vpn.authFile}"
          "--auth-nocache"
          "--script-security 2"
          "--up ${vpnUp} --down ${vpnDown}"
          # IPv4 only: IPv6 is off in the namespace.
          "--pull-filter ignore route-ipv6 --pull-filter ignore ifconfig-ipv6"
        ];
        Restart = "on-failure";
        RestartSec = "15s";
      };
    };

    # aria2 listens inside the namespace; AriaNg and other tailnet clients still
    # reach its RPC on the host's port.
    systemd.services.aria2-vault-rpc-proxy = lib.mkIf vpn.enable {
      description = "Forward aria2's RPC port to the download namespace";
      wantedBy = [ "multi-user.target" ];
      after = [ "vault-dl-netns.service" ];
      serviceConfig = {
        ExecStart = "${pkgs.socat}/bin/socat TCP-LISTEN:${toString cfg.rpcPort},fork,reuseaddr TCP:${nsAddr}:${toString cfg.rpcPort}";
        DynamicUser = true;
        Restart = "always";
        RestartSec = "5s";
      };
    };
  };
}
