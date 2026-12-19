#!/usr/bin/env python3
"""JARVIS OS CLI Controller (jarvisctl) - talks to jarvisd over /tmp/jarvisd.sock."""
import json
import socket
import sys

SOCK_PATH = "/tmp/jarvisd.sock"


def send(req):
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(2.0)
    s.connect(SOCK_PATH)
    s.sendall((json.dumps(req) + "\n").encode("utf-8"))
    data = s.recv(4096).decode("utf-8", "ignore").strip()
    s.close()
    return json.loads(data) if data else {}


def main():
    args = sys.argv[1:]
    if not args or args[0] in ("-h", "--help"):
        print("Usage: jarvisctl [status|wake|sleep|toggle|stop|faster|slower|preview|profile [name]|camera <idx|url>|exec <action>]")
        return
    cmd = args[0]
    req = {"op": cmd}
    if cmd == "profile" and len(args) > 1:
        req["name"] = args[1]
    elif cmd == "camera" and len(args) > 1:
        req["source"] = args[1]
    elif cmd == "exec" and len(args) > 1:
        req["action"] = args[1]
    try:
        resp = send(req)
        print(json.dumps(resp, indent=2))
    except Exception as err:
        print(f"jarvisctl error (is jarvisd running?): {err}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
