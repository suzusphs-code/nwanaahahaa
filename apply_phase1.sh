#!/usr/bin/env bash
# JARVIS Mono / Phase 1. Run from a saved file as the desktop user.
# bash apply_phase1.sh --check | --diff | --apply | --verify | --restore last
# The Python driver reads its own embedded payload. No extraction or temp file on --check.
set -euo pipefail
umask 077
exec python3 -I -B -S -c 'import sys,pathlib
p=sys.argv.pop(1)
sys.argv[0]=p
src=pathlib.Path(p).read_text(encoding="utf-8").split("\n: <<\x27PHASE1_PY\x27\n",1)[1].rsplit("\nPHASE1_PY",1)[0]
exec(compile(src,p,"exec"))' "$0" "$@"
: <<'PHASE1_PY'
"""Atomic per-file migration for the specific audited JARVIS Mono installation."""
import base64, difflib, fcntl, hashlib, json, os, re, shutil, signal, socket, stat
import struct, subprocess as sp, sys, tempfile, time, uuid, zlib
from pathlib import Path

HOME = Path.home()
UID = os.getuid()
ROOT = HOME/'.local/state/jarvis/phase1-backups'
RUN = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{UID}")/"jarvis"
S = ".config/sway/config"
Q = ".config/quickshell/jarvis/shell.qml"
D = ".jarvis-os/jarvisd_linux.py"
V = ".jarvis-os/jarvis-voiced.py"
M = ".jarvis-os/jarvis_phase1.py"
VENV = {D:"venv", V:"voice-venv"}
SYSTEM = [f"{name}@{UID}.service" for name in ("jarvisd","jarvis-voiced")]
LEGACY = ["jarvisd.service","jarvis-voiced.service"] + SYSTEM
UNITS = {".config/systemd/user/"+name:name for name in LEGACY}
ENV = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")
for key in ("BASH_ENV","ENV","PYTHONHOME","PYTHONPATH","PYTHONOPTIMIZE","PYTHONSTARTUP"):
    ENV.pop(key,None)

# [before SHA-256, after SHA-256, line replacement operations]
FILES = json.loads(zlib.decompress(base64.b64decode("""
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
""")))
TOUCH = [p for p,(_,_,ops) in FILES.items() if ops]
ORDER = sorted(TOUCH,key=lambda p: 3 if p==Q else 2 if p==S else 0 if FILES[p][0] is None else 1)
HELP = """JARVIS Mono Phase 1. Run as the desktop account from a saved file.
  --check         Read-only baseline, in-memory syntax and offline self-tests
  --diff          Review the proposed patch on stdout
  --apply         Back up, validate, install and reload (also the default)
  --verify        Read live ownership, peer PIDs, shield and shell health
  --restore last  Restore the latest successful install, with rollback protection

Stop the two system instances manually before --apply or --restore last.
Run --apply in Sway. An offline restore from a TTY skips reload.
No sudo, package upgrades, venv changes or persistent USB/firewall edits.
Privacy state belongs to the daemon and is never rolled back with code."""
def require(ok, why):
    if not ok:
        raise RuntimeError(why)

def run(*cmd, data=None, env=None, limit=12, check=True):
    r=sp.run(list(map(str,cmd)),input=data,capture_output=True,timeout=limit,env=env or ENV)
    if check and r.returncode:
        raise RuntimeError(f"{cmd[0]} {str(cmd[1])[:50]} failed ({r.returncode})\n"+
                           (r.stdout+r.stderr).decode(errors="replace")[-1600:])
    return r

def sha(b):
    return None if b is None else hashlib.sha256(b).hexdigest()

def safe(key):
    p=HOME/key
    require(not Path(key).is_absolute() and '..' not in Path(key).parts
            and p.parent.resolve()==p.parent, f"Unexpected parent or symlink at {p}")
    return p

def read(key):
    p=safe(key)
    require(not p.is_symlink(), f"Refusing symlink {p}")
    if not p.exists():
        return None
    require(p.is_file() and p.stat().st_uid==UID, f"Expected regular file owned by you at {p}")
    return p.read_bytes()

def inspect_tree():
    before={k:read(k) for k in FILES}
    unknown=[k for k,(a,b,_) in FILES.items() if sha(before[k]) not in (a,b)]
    require(not unknown, "Files changed or missing since the audit. No overwrite allowed.\n  "+"\n  ".join(unknown))
    installed=all(sha(before[k])==b for k,(_,b,_) in FILES.items())
    require(installed or all(sha(before[k])==a for k,(a,_,_) in FILES.items()),
            "Mixed installation. Inspect the backup journal and use --restore last.")
    after=before.copy()
    if not installed:
        for k in TOUCH:
            lines=(before[k] or b"").decode().splitlines(keepends=True)
            for i,j,replacement in reversed(FILES[k][2]):
                lines[i:j]=[replacement]
            after[k]=''.join(lines).encode()
            require(sha(after[k])==FILES[k][1],f"Embedded patch failed checksum for {k}")
    return before,after,installed

def static(tree):
    files={str(f.relative_to(HOME)):f.read_bytes() for f in (HOME/'.local/bin').glob('jarvis*')
           if f.is_file() and not f.is_symlink()}
    files.update(tree)
    num=0
    for k,b in files.items():
        if not b:continue
        first=b.split(b'\n',1)[0]
        if first.startswith(b'#!') and (b'bash' in first or first.endswith(b'/sh')):
            try:run("bash","--noprofile","--norc","-n",data=b)
            except RuntimeError as exc: raise RuntimeError(f"{k}: {exc}") from exc
            num+=1
        elif k.endswith('.py') or (first.startswith(b'#!') and b'python' in first):
            compile(b,k,'exec')
    require(b'target: "jarvisLook"' in tree[Q] and b'mono-v1' in tree[Q],"Mono IPC is missing")
    print(f"PASS  bash -n ({num} helpers), Python syntax and Mono entry point")

MEMTEST = r"""
import sys,types,json
common,body,name=json.load(sys.stdin)
mod=types.ModuleType("jarvis_phase1")
mod.__file__="jarvis_phase1.py"
sys.modules[mod.__name__]=mod
exec(compile(common,mod.__file__,"exec"),mod.__dict__)
sys.argv=[name,"--selftest"]
exec(compile(body,name,"exec"),{"__name__":"__main__","__file__":name})
"""
def offline(tree):
    for k in VENV:
        data=json.dumps([tree[M].decode(),tree[k].decode(),k]).encode()
        r=run(sys.executable,"-I","-B","-S","-c",MEMTEST,data=data,
              env=dict(ENV,XDG_RUNTIME_DIR=f"/run/user/{UID}"))
        require(b"PASS" in r.stdout, f"No self-test results from {k}")
        print(f"PASS  in-memory {Path(k).name} --selftest")

def python_for(k):
    return HOME/".jarvis-os"/VENV[k]/"bin/python"

def dependencies(strict=False):
    missing=[str(p) for p in map(python_for,VENV) if not os.access(p,os.X_OK)]
    missing += [x for x in ("sway","swaymsg","quickshell","systemctl","flock","pgrep","pkill","wpctl","swaylock","nmcli")
                if not shutil.which(x)]
    for name in ("hand_landmarker.task","vosk-model-small-en-us-0.15"):
        p=HOME/".local/share/jarvis"/name
        if not p.exists():print("CHECK  local model path",p)
    if missing:print("MISSING  "+", ".join(missing))
    if strict:
        require(not missing, "Resolve missing dependencies manually before installation.")
        for key,mods in ((D,'cv2, numpy, evdev, mediapipe'),(V,'numpy, vosk')):
            run(python_for(key),'-E','-s','-B','-c','import '+mods,limit=40)
        print("PASS  both venv import checks")

def selftests(base,work):
    # The older scripts create a runtime directory on import. Isolate it.
    testenv=dict(ENV,XDG_RUNTIME_DIR=str(work/'test-runtime'))
    for k in VENV:
        r=run(python_for(k),"-E","-s","-B",base/k,"--selftest",env=testenv,limit=45)
        require(b'PASS' in r.stdout, f"No self-test results from {k}")
        print(f"PASS  {VENV[k]} {Path(k).name} --selftest")

def validate_sway(path):
    run("sway","-C","-c",path,limit=25)
    print("PASS  sway -C",path)

def stage(tree,work):
    static(tree)
    stage=work/"staged"
    for k in (M,D,V):
        if tree[k] is None:continue
        (stage/k).parent.mkdir(mode=0o700,parents=True,exist_ok=True)
        (stage/k).write_bytes(tree[k])
    selftests(stage,work)
    # Same directory for relative Sway includes.
    with tempfile.NamedTemporaryFile(dir=(HOME/S).parent,prefix=".phase1-") as f:
        f.write(tree[S])
        f.flush()
        validate_sway(f.name)


def unit(name,user=False):
    r=run("systemctl",*(["--user"] if user else []),"show",name,
          "--property=LoadState,ActiveState,MainPID,UnitFileState","--no-pager",check=False)
    info=dict(line.split("=",1) for line in r.stdout.decode().splitlines() if "=" in line)
    require(info.get('LoadState') and info.get('ActiveState'),
            f"Cannot inspect {'user' if user else 'system'} service {name}. Check the session bus.")
    return info

def owners(stopped=False):
    for name in SYSTEM:
        u=unit(name)
        require(u['LoadState']=='loaded',f"Expected existing system unit {name}. Check systemctl cat {name}")
        if stopped:
            require(u["ActiveState"] in ("inactive","failed") and int(u.get('MainPID',0))==0,
                    "Stop the current code before changing it. Run separately and retry:\n  sudo systemctl stop "+" ".join(SYSTEM[::-1]))
        if u.get('UnitFileState')!="enabled":
            print("MANUAL  Check login activation with systemctl is-enabled", name)
    result={}
    for key,name in UNITS.items():
        u=unit(name,True)
        require(u['ActiveState'] in ('active','inactive','failed'), f"Wait for user unit {name} to settle")
        result[key]={"active":u["ActiveState"]=="active","load":u['LoadState']}
    return result

def user_op(*args):
    run('systemctl','--user',*args,limit=40)

def check_masks(keys):
    for k in keys:
        u=unit(UNITS[k],True)
        require(u["LoadState"]=="masked" and u['ActiveState'] in ('inactive','failed'),
                f"Duplicate service still available through user manager: {UNITS[k]}")

def peer(name,sock):
    u=unit(name)
    require(u["ActiveState"]=='active', f"System service down: {name}")
    with socket.socket(socket.AF_UNIX,socket.SOCK_STREAM) as conn:
        conn.settimeout(3)
        conn.connect(str(RUN/sock))
        pid,uid,_=struct.unpack('3i',conn.getsockopt(socket.SOL_SOCKET,socket.SO_PEERCRED,12))
        require(uid==UID and pid==int(u["MainPID"]),f"Wrong owner of {sock}")
        conn.sendall(b'{"op":"status"}\n')
        d=json.loads(conn.makefile('rb').readline(16384))
    require(d.get('ok') and d.get('phase1')==1,f"Restart {name} with the new files")
    print("PASS ",name, "owns",sock, "PID",pid)
    return d

def receipt():
    try:return (RUN/'phase1-launch.pid').read_bytes()
    except FileNotFoundError:return None

def handshake(new,prior=None,launch=False):
    exe=shutil.which("qs") or "quickshell"
    end=time.monotonic()+(18 if launch else 5)
    while time.monotonic()<end:
        if not launch or not new or (receipt() and receipt()!=prior):
            try:
                r=run(exe,"-p",HOME/Q,"ipc","call","jarvisLook","phase1" if new else "ready",
                      limit=2,check=False)
                if r.returncode==0 and (b"phase1-v1" if new else b"mono-v1") in r.stdout:
                    print("PASS  Quickshell jarvisLook IPC")
                    return
            except sp.TimeoutExpired:pass
        time.sleep(.3)
    raise RuntimeError("JARVIS shell did not confirm startup. Check "+str(RUN/'quickshell.log'))

def verify():
    require(inspect_tree()[2],"Phase 1 files are not installed")
    for k,state in owners().items():
        require(not state["active"] and state["load"] in ("not-found","masked"),
                f"Legacy user unit still available: {UNITS[k]}")
    v=peer(SYSTEM[1],"voice.sock")
    d=peer(SYSTEM[0],"jarvisd.sock")
    print("Voice",v.get("state"),"· model ready",v.get("model_ready"))
    print("Consent",d["camera_consent"],"· shield",d["protection"],"· mic muted",d["mic_muted"])
    status=json.loads((RUN/"status.json").read_bytes())
    require(status.get("session")==d["session"] and -.5<=time.time()-status['ts']<3.2,
            "Gesture status is stale")
    voice=json.loads((RUN/"voice_status.json").read_bytes())
    require(voice.get('phase1')==1 and -.5<=time.time()-voice['ts']<8.5,"Voice heartbeat is stale")
    require(d.get("protection") in ("open","dark"), d.get("privacy_detail") or "Protection not confirmed yet")
    if d["privacy"]:
        require(d['mic_muted'] and d['voice_stopped'] and d['camera_closed'],"Go Dark incomplete")
    else:
        print("Camera live",status["cam_ok"],status["msg"])
    handshake(True)
    print("Service checks passed. Physical input and real capture still need testing.")

def metadata(path):
    if path.is_symlink():
        s=path.lstat()
        require(s.st_uid==UID, f"Expected link owned by you: {path}")
        return {"link":os.readlink(path),"mtime":s.st_mtime_ns,"gid":s.st_gid}
    if not path.exists():return {"absent":True}
    s=path.stat()
    require(stat.S_ISREG(s.st_mode) and s.st_uid==UID and s.st_nlink==1,
            f"Expected single regular file owned by you at {path}")
    return {"sha":sha(path.read_bytes()),"mode":stat.S_IMODE(s.st_mode),"gid":s.st_gid,
            "mtime":s.st_mtime_ns}

def durable(path):
    fd=os.open(path,os.O_RDONLY)
    try:os.fsync(fd)
    finally:os.close(fd)

def write(path,data,mode=0o600,source=None,link=None):
    path.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
    tmp=path.parent/(".p1-"+uuid.uuid4().hex)
    try:
        if link is not None:tmp.symlink_to(link)
        else:
            if source is not None:
                shutil.copy2(source,tmp)
                if tmp.stat().st_gid!=source.stat().st_gid:
                    os.chown(tmp,-1,source.stat().st_gid)
            else:
                with tmp.open('xb') as f:f.write(data)
                tmp.chmod(mode)
            durable(tmp)
        os.replace(tmp,path)
        durable(path.parent)
    finally:tmp.unlink(missing_ok=True)

def save(work,units,states):
    info={"uid":UID,"home":str(HOME),"files":{},"units":{k:states[k]['active'] for k in units}}
    for k in [*FILES,*units]:
        p=safe(k)
        src=metadata(p)
        info["files"][k]=src
        if "sha" in src:
            copy=work/"files"/k
            write(copy,None,source=p)
            require(metadata(copy)==src,f"Backup verification failed: {p}")
    write(work/'manifest.json',json.dumps(info,sort_keys=True,indent=2).encode())
    print("Verified backup",work)
    return info

def record(work,k,entry):
    src=work/"files"/k
    if 'sha' in entry:
        require(not src.is_symlink() and metadata(src)==entry,f"Damaged backup: {k}")
    else:
        require(entry=={"absent":True} or (k in UNITS and set(entry)=={'link','mtime','gid'}),f"Bad backup: {k}")
    return src

def recover(work,info,k):
    entry=info['files'][k]
    src=record(work,k,entry)
    p=safe(k)
    if entry.get("absent"):
        p.unlink(missing_ok=True)
        if p.parent.exists():durable(p.parent)
    elif "link" in entry:
        write(p,None,link=entry["link"])
        if p.lstat().st_gid!=entry["gid"]:
            os.chown(p,-1,entry["gid"],follow_symlinks=False)
        os.utime(p,ns=(p.lstat().st_atime_ns,entry["mtime"]),follow_symlinks=False)
    else:write(p,None,source=src)
    require(metadata(p)==entry,f"Cannot restore {p}")

def previous():
    marker=ROOT/'last'
    require(marker.is_file(),"No successful Phase 1 backup found")
    name=marker.read_text().strip()
    require(re.fullmatch(r"apply-[0-9]+-[0-9a-f]{10}",name),"Bad backup index")
    work=ROOT/name
    require(work.is_dir() and not work.is_symlink(),"Missing or redirected backup")
    info=json.loads((work/"manifest.json").read_bytes())
    require(info['uid']==UID and info['home']==str(HOME) and set(info["units"])<=set(UNITS)
            and set(info["files"])==set(FILES)|set(info["units"]), "Wrong backup manifest")
    tree={}
    for k,entry in info["files"].items():
        src=record(work,k,entry)
        if k in FILES:
            require(entry.get('sha')==FILES[k][0],f"Unknown pre-install version: {k}")
            tree[k]=src.read_bytes() if 'sha' in entry else None
    return work,info,tree

def write_mode(k,entry):
    if k.startswith('.local/bin/'):return 0o755
    return entry.get("mode",0o600) & 0o777

def signal_exit(signum,frame):
    raise InterruptedError("Received signal "+str(signum))

def transaction(restore):
    require(UID!=0,"Run as the desktop user without sudo")
    live=bool(os.environ.get("SWAYSOCK"))
    require(live or restore,"Use a terminal inside your Sway session")
    require(ROOT.resolve()==ROOT,"Refusing redirected backup directory")
    ROOT.mkdir(mode=0o700,parents=True,exist_ok=True)
    require(ROOT.stat().st_uid==UID and not ROOT.stat().st_mode&0o077,
            f"Expected private backup directory at {ROOT}")
    lock=os.open(ROOT,os.O_RDONLY|os.O_DIRECTORY)
    fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
    before,after,installed=inspect_tree()
    if installed!=restore:
        print("Already installed." if installed else "Already at the original version.")
        return
    if restore:origin,old,after=previous()
    else:
        offline(after)
        dependencies(True)
    states=owners(True)
    if restore:
        units=list(old['units'])
        check_masks(units)
        for k in units:
            require(metadata(safe(k)).get("link")=="/dev/null",f"User mask changed: {k}")
    else:
        units=[k for k,u in states.items() if u["load"] not in ("not-found","masked") or u["active"]]
    if live:run("swaymsg","-t","get_version")
    label="restore" if restore else "apply"
    work=ROOT/f"{label}-{time.time_ns()}-{uuid.uuid4().hex[:10]}"
    work.mkdir(mode=0o700)
    backup=save(work,units,states)
    for k in FILES:
        require(backup['files'][k].get('sha')==sha(before[k]),"File changed during backup: "+k)
    run("bash","-n",Path(sys.argv[0]).resolve())
    stage(after,work)
    if not restore:
        # Test rollback viability against the original on-disk files as well.
        selftests(HOME,work)
        validate_sway(HOME/S)
    dirty=[]
    reloaded=False
    managed=False
    starting=[]
    mark=ROOT/"last"
    prior_mark=mark.read_bytes() if mark.is_file() else None
    signals=(signal.SIGHUP,signal.SIGINT,signal.SIGTERM)
    for sig in signals:signal.signal(sig,signal_exit)
    try:
        if units:
            managed=True
            for k in units:
                if states[k]["active"]:user_op("stop",UNITS[k])
            if not restore:
                for k in units:
                    require(metadata(safe(k))==backup["files"][k],f"Unit changed: {k}")
                    dirty.append(k)
                    write(safe(k),None,link="/dev/null")
                user_op("daemon-reload")
                check_masks(units)
        for k in ORDER:
            p=safe(k)
            require(metadata(p)==backup['files'][k],f"File changed during install: {k}")
            dirty.append(k)
            if restore:recover(origin,old,k)
            else:write(p,after[k],write_mode(k,backup['files'][k]))
        if restore and units:
            for k in units:
                dirty.append(k)
                recover(origin,old,k)
            user_op("daemon-reload")
        actual={k:read(k) for k in FILES}
        require(actual==after,"Installed contents do not match staged files")
        static(actual)
        selftests(HOME,work)
        validate_sway(HOME/S)
        if live:
            prior=receipt()
            reloaded=True
            run("swaymsg","-q","reload")
            time.sleep(.65)
            handshake(not restore,prior,True)
        if restore:
            for k in units:
                if old["units"][k]:
                    starting.append(k)
                    user_op("start",UNITS[k])
        write(work/"complete",b"OK\n")
        if not restore:write(mark,(work.name+"\n").encode())
    except BaseException:
        for sig in signals:signal.signal(sig,signal.SIG_IGN)
        print("Operation failed. Rolling back.",file=sys.stderr)
        failures=[]
        def attempt(action,*args):
            try:action(*args)
            except BaseException as e:failures.append(str(e))
        for k in starting:attempt(user_op,"stop",UNITS[k])
        for k in reversed(dirty):attempt(recover,work,backup,k)
        if managed:
            attempt(user_op,"daemon-reload")
            for k in units:
                if states[k]["active"]:attempt(user_op,"start",UNITS[k])
        if not restore:
            if prior_mark is not None:attempt(write,mark,prior_mark)
            else:attempt(mark.unlink,True)
        if reloaded and not failures:
            try:
                static(before)
                selftests(HOME,work)
                validate_sway(HOME/S)
                prior=receipt()
                run("swaymsg","-q","reload")
                time.sleep(.65)
                handshake(restore,prior,True)
            except BaseException as e:failures.append("Reload after recovery: "+str(e))
        if failures:
            raise RuntimeError("Recovery needs attention. Backup "+str(work)+"\n"+"\n".join(failures))
        print("Rolled back changed files and managed user services.",file=sys.stderr)
        raise
    print(("Restored pre-Phase 1 code." if restore else "Phase 1 installed.")+
          (" Sway reload skipped outside session." if not live else ""))
    if restore:
        print("Older code does not enforce the new consent file. Check prior user units before starting services.")
    else:
        print("MANUAL  sudo systemctl start "+" ".join(SYSTEM))
        print("Wait for startup, then run bash apply_phase1.sh --verify")
        print("Session startup ordering takes effect on the next login.")

def main(args):
    if args in (["--help"],["-h"]):print(HELP)
    elif args in (["--check"],["--diff"]):
        before,after,installed=inspect_tree()
        if args==["--diff"]:
            for k in ORDER:
                sys.stdout.writelines(difflib.unified_diff((before[k] or b'').decode().splitlines(True),
                    after[k].decode().splitlines(True),fromfile="old/"+k,tofile="new/"+k))
            return
        run("bash","-n",Path(sys.argv[0]).resolve())
        static(after)
        offline(after)
        dependencies()
        print("Already installed" if installed else f"Plan: {len(TOUCH)} files, four unchanged QML siblings, mask detected legacy user instances.")
        print("Read-only check complete. Live venv, service, Sway and IPC checks are separate.")
    elif args==["--verify"]:verify()
    elif args in ([],["--apply"],["--restore","last"]):transaction(args==["--restore","last"])
    else:raise SystemExit(HELP)

try:main(sys.argv[1:])
except (Exception,KeyboardInterrupt) as e:
    print("ERROR",e or "interrupted",file=sys.stderr)
    sys.exit(1)

PHASE1_PY
