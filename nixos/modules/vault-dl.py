"""vault-dl: a small HTTP service that takes a link and downloads it into the vault.

magnet:, .torrent and http(s)/ftp links go to aria2 (the aria2-vault service, which
never seeds); mega.nz links go to megadl in a transient unit, like vault-mega. With
the VPN on, both run inside the download network namespace.

API (Bearer token from /var/lib/vault-dl/token):
  POST   /downloads        {"url": ..., "dir": <path relative to the vault>} -> {"id", "via"}
  GET    /downloads        -> [{"id", "state", "error", "done_bytes", "total_bytes", "files"}]
  DELETE /downloads/<id>   cancels and forgets it
  POST   /scans            {"path": <file or folder relative to the vault>} -> {"id"}
  GET    /scans/<id>       -> {"state", "findings": [{"path", "signature"}], "error", "engine"}

Download states: waiting, active, complete, error, removed. Scan states: running,
clean, infected, error (scans are kept in memory for a day). File paths are relative
to the vault. Scans go through ClamAV's daemon (clamdscan --fdpass), which reads the
files through descriptors this root service opens, so clamd needs no access to the
vault itself.
Listens on all interfaces; the firewall opens the port on tailscale0 only.
Listens on all interfaces; the firewall opens the port on tailscale0 only.
"""

import hmac
import json
import os
import secrets
import subprocess
import sys
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

CFG = json.loads(os.environ["VAULT_DL_CONFIG"])
VAULT = CFG["vault"]  # /tank/vault
STATE = CFG["stateDir"]  # /var/lib/vault-dl
USER = CFG["user"]  # aria2vault
GROUP = CFG.get("group", USER)
MEGA_JOBS = os.path.join(STATE, "mega")


def token():
    with open(os.path.join(STATE, "token")) as f:
        return f.read().strip()


def aria2_secret():
    with open(CFG["aria2SecretFile"]) as f:
        return f.read().strip()


def aria2(method, *params):
    body = json.dumps(
        {
            "jsonrpc": "2.0",
            "id": "vault-dl",
            "method": "aria2." + method,
            "params": ["token:" + aria2_secret(), *params],
        }
    ).encode()
    req = urllib.request.Request(
        CFG["aria2Rpc"], data=body, headers={"Content-Type": "application/json"}
    )
    with urllib.request.urlopen(req, timeout=10) as r:
        out = json.load(r)
    if "error" in out:
        raise RuntimeError(out["error"].get("message", "aria2 error"))
    return out["result"]


def classify(url):
    u = url.strip().lower()
    if u.startswith("magnet:") or u.endswith(".torrent"):
        return "aria2"
    for scheme in ("https://", "http://"):
        if u.startswith(scheme):
            host = u[len(scheme):].split("/")[0].split("?")[0].split("#")[0]
            if host in ("mega.nz", "mega.co.nz") or host.endswith(".mega.nz"):
                return "mega"
            return "aria2"
    if u.startswith("ftp://") or u.startswith("sftp://"):
        return "aria2"
    return None


def vault_unlocked():
    if not CFG.get("checkMounted", True):  # local tests only
        return True
    return subprocess.run(["mountpoint", "-q", VAULT]).returncode == 0


def safe_dir(rel):
    rel = rel.strip().strip("/")
    parts = rel.split("/")
    if not rel or any(p in ("", ".", "..") for p in parts) or rel.startswith("/"):
        raise ValueError("dir must be a relative path inside the vault")
    return os.path.join(VAULT, rel)


def make_dir(path):
    """Creates path and any missing parents inside the vault, owned by the download
    user, setgid and group-writable (as vault-mega does for its folder)."""
    cur = VAULT
    for part in os.path.relpath(path, VAULT).split("/"):
        cur = os.path.join(cur, part)
        if not os.path.isdir(cur):
            os.mkdir(cur)
            subprocess.run(["chown", f"{USER}:{GROUP}", cur], check=True)
            os.chmod(cur, 0o2775)


def rel(p):
    return os.path.relpath(p, VAULT)


# -- aria2 ----------------------------------------------------------------------

KEYS = ["gid", "status", "totalLength", "completedLength", "files", "errorMessage", "followedBy"]


def aria2_jobs():
    every = aria2("tellActive", KEYS) + aria2("tellWaiting", 0, 1000, KEYS) + aria2(
        "tellStopped", 0, 1000, KEYS
    )
    by_gid = {j["gid"]: j for j in every}
    out = []
    for j in every:
        # A magnet's first job only fetches the metadata, then hands over to the
        # real download ("followedBy"). Report that one under the first job's id.
        cur = j
        while cur.get("followedBy"):
            nxt = by_gid.get(cur["followedBy"][0])
            if not nxt:
                break
            cur = nxt
        if any(j["gid"] in (o.get("followedBy") or []) for o in every):
            continue  # reported through its parent
        state = {"paused": "waiting"}.get(cur["status"], cur["status"])
        files = [
            rel(f["path"])
            for f in cur.get("files", [])
            if f.get("path") and not f["path"].startswith("[METADATA]")
        ]
        out.append(
            {
                "id": "aria2:" + j["gid"],
                "state": state,
                "error": cur.get("errorMessage") or None,
                "done_bytes": int(cur.get("completedLength", 0)),
                "total_bytes": int(cur.get("totalLength", 0)),
                "files": files if state == "complete" else [],
            }
        )
    return out


# -- mega -----------------------------------------------------------------------


def mega_start(url, path):
    # The unit runs as the download user and writes its exit code here.
    os.makedirs(MEGA_JOBS, exist_ok=True)
    subprocess.run(["chown", f"{USER}:{GROUP}", MEGA_JOBS], check=True)
    os.chmod(MEGA_JOBS, 0o2775)
    unit = f"mega-dl-{int(time.time())}-{secrets.token_hex(3)}"
    rc = os.path.join(MEGA_JOBS, unit + ".rc")
    netns = CFG.get("netns")
    props = [
        "--property=UMask=0002",
        "--property=ProtectSystem=strict",
        f"--property=ReadWritePaths={VAULT} {MEGA_JOBS}",
        "--property=PrivateTmp=yes",
        "--property=NoNewPrivileges=yes",
    ]
    if netns:
        props += [
            f"--property=NetworkNamespacePath=/run/netns/{netns}",
            f"--property=BindReadOnlyPaths={CFG['resolvConf']}:/etc/resolv.conf",
            f"--property=BindsTo={CFG['vpnUnit']}",
            f"--property=After={CFG['vpnUnit']}",
        ]
    # The exit code goes to a file: the unit itself is gone once it finishes.
    script = 'megadl --no-progress --path "$1" "$2"; echo $? > "$3"'
    subprocess.run(
        [
            "systemd-run", "--quiet", "--collect", f"--unit={unit}", "--slice=mega-dl.slice",
            f"--uid={USER}", f"--gid={GROUP}", "--setenv=XDG_CACHE_HOME=/tmp",
            f"--setenv=PATH={CFG['megaPath']}", *props,
            "sh", "-c", script, "sh", path, url, rc,
        ],
        check=True,
    )
    with open(os.path.join(MEGA_JOBS, unit + ".json"), "w") as f:
        json.dump({"url": url, "dir": path}, f)
    return unit


def files_under(path):
    out = []
    for root, _, names in os.walk(path):
        for n in names:
            out.append(os.path.join(root, n))
    return out


def mega_jobs():
    out = []
    if not os.path.isdir(MEGA_JOBS):
        return out
    for name in sorted(os.listdir(MEGA_JOBS)):
        if not name.endswith(".json"):
            continue
        unit = name[:-5]
        with open(os.path.join(MEGA_JOBS, name)) as f:
            job = json.load(f)
        rc_file = os.path.join(MEGA_JOBS, unit + ".rc")
        files = files_under(job["dir"]) if os.path.isdir(job["dir"]) else []
        size = sum(os.path.getsize(p) for p in files if os.path.exists(p))
        error = None
        if os.path.exists(rc_file):
            with open(rc_file) as f:
                code = f.read().strip()
            state = "complete" if code == "0" else "error"
            if code != "0":
                error = f"megadl exited with {code} (journalctl -u {unit})"
        else:
            active = subprocess.run(
                ["systemctl", "is-active", unit + ".service"], capture_output=True, text=True
            ).stdout.strip()
            state = "active" if active in ("active", "activating") else "error"
            if state == "error":
                error = "megadl stopped without finishing (vault locked, VPN down, or cancelled)"
        out.append(
            {
                "id": "mega:" + unit,
                "state": state,
                "error": error,
                "done_bytes": size,
                "total_bytes": 0,
                "files": [rel(p) for p in files] if state == "complete" else [],
            }
        )
    return out


def mega_remove(unit):
    subprocess.run(["systemctl", "stop", unit + ".service"], capture_output=True)
    for ext in (".json", ".rc"):
        try:
            os.remove(os.path.join(MEGA_JOBS, unit + ext))
        except FileNotFoundError:
            pass


# -- virus scans ----------------------------------------------------------------

SCANS = {}
SCANS_LOCK = threading.Lock()
SCAN_TTL = 24 * 3600


def safe_path(rel_path):
    """A file or folder inside the vault, given relative to it."""
    p = rel_path.strip().strip("/")
    if not p or any(c in ("", ".", "..") for c in p.split("/")):
        raise ValueError("path must be relative and inside the vault")
    full = os.path.join(VAULT, p)
    if not os.path.exists(full):
        raise ValueError(f"{p} doesn't exist")
    return full


def scan_engine():
    try:
        out = subprocess.run(CFG["scanCommand"][:1] + ["--version"], capture_output=True, text=True, timeout=20)
        return out.stdout.strip()  # "ClamAV 1.4.3/27512/Mon Dec 23 08:25:01 2026"
    except Exception:
        return None


def run_scan(scan_id, full):
    findings, error = [], None
    try:
        out = subprocess.run(CFG["scanCommand"] + [full], capture_output=True, text=True)
        # "<path>: <Signature> FOUND" per hit; exit 0 clean, 1 found, 2 error.
        for line in out.stdout.splitlines():
            if line.endswith(" FOUND"):
                path, _, sig = line[: -len(" FOUND")].rpartition(": ")
                findings.append({"path": rel(path), "signature": sig})
            elif line.endswith(" ERROR") and out.returncode == 2:
                error = line
        if out.returncode == 0:
            state = "clean"
        elif out.returncode == 1 or findings:
            state = "infected"
        else:
            state = "error"
            error = error or (out.stderr.strip() or f"scanner exited with {out.returncode}")
    except Exception as e:
        state, error = "error", str(e)
    with SCANS_LOCK:
        SCANS[scan_id].update(state=state, findings=findings, error=error, finished=time.time())


def scan_start(rel_path):
    full = safe_path(rel_path)
    scan_id = secrets.token_hex(8)
    with SCANS_LOCK:
        now = time.time()
        for k in [k for k, v in SCANS.items() if v.get("finished") and now - v["finished"] > SCAN_TTL]:
            del SCANS[k]
        SCANS[scan_id] = {
            "state": "running",
            "findings": [],
            "error": None,
            "engine": scan_engine(),
            "path": rel(full),
            "started": now,
        }
    threading.Thread(target=run_scan, args=(scan_id, full), daemon=True).start()
    return scan_id


# -- HTTP -----------------------------------------------------------------------


class Handler(BaseHTTPRequestHandler):
    server_version = "vault-dl"

    def reply(self, code, obj):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def authorized(self):
        got = self.headers.get("Authorization", "")
        if hmac.compare_digest(got, "Bearer " + token()):
            return True
        self.reply(401, {"error": "bad token"})
        return False

    def do_GET(self):
        if not self.authorized():
            return
        if self.path.startswith("/scans/"):
            with SCANS_LOCK:
                scan = SCANS.get(self.path[len("/scans/"):])
                scan = dict(scan) if scan else None
            if not scan:
                return self.reply(404, {"error": "no such scan (the service restarted?)"})
            return self.reply(200, scan)
        if self.path.rstrip("/") != "/downloads":
            return self.reply(404, {"error": "not found"})
        jobs = []
        try:
            jobs += aria2_jobs()
        except Exception as e:  # aria2 is stopped while the vault is locked
            print(f"aria2: {e}", file=sys.stderr)
        jobs += mega_jobs()
        self.reply(200, jobs)

    def do_POST(self):
        if not self.authorized():
            return
        if self.path.rstrip("/") == "/scans":
            try:
                req = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))))
                if not vault_unlocked():
                    return self.reply(409, {"error": "the vault is locked"})
                return self.reply(200, {"id": scan_start(req["path"])})
            except (KeyError, ValueError) as e:
                return self.reply(400, {"error": str(e)})
        if self.path.rstrip("/") != "/downloads":
            return self.reply(404, {"error": "not found"})
        try:
            req = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))))
            url = req["url"].strip()
            via = classify(url)
            if not via:
                return self.reply(400, {"error": "not a link vault-dl handles"})
            if not vault_unlocked():
                return self.reply(409, {"error": "the vault is locked"})
            path = safe_dir(req["dir"])
            make_dir(path)
            if via == "aria2":
                gid = aria2("addUri", [url], {"dir": path})
                return self.reply(200, {"id": "aria2:" + gid, "via": via})
            if "#" not in url:
                return self.reply(400, {"error": "a mega.nz link needs its #key part"})
            unit = mega_start(url, path)
            return self.reply(200, {"id": "mega:" + unit, "via": via})
        except (KeyError, ValueError) as e:
            return self.reply(400, {"error": str(e)})
        except Exception as e:
            return self.reply(500, {"error": str(e)})

    def do_DELETE(self):
        if not self.authorized():
            return
        prefix = "/downloads/"
        if not self.path.startswith(prefix):
            return self.reply(404, {"error": "not found"})
        job = self.path[len(prefix):]
        try:
            if job.startswith("aria2:"):
                gid = job[6:]
                for method in ("forceRemove", "removeDownloadResult"):
                    try:
                        aria2(method, gid)
                    except Exception:
                        pass
            elif job.startswith("mega:"):
                unit = job[5:]
                if "/" in unit or not unit.startswith("mega-dl-"):
                    return self.reply(400, {"error": "bad id"})
                mega_remove(unit)
            else:
                return self.reply(404, {"error": "unknown job"})
            self.reply(200, {})
        except Exception as e:
            self.reply(500, {"error": str(e)})

    def log_message(self, fmt, *args):
        # The journal gets the method and path only; links and tokens stay out of it.
        print(f"{self.command} {self.path.split('?')[0]} -> {args[1] if len(args) > 1 else ''}",
              file=sys.stderr)


def main():
    ThreadingHTTPServer(("0.0.0.0", CFG["port"]), Handler).serve_forever()


if __name__ == "__main__":
    main()
