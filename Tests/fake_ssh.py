#!/usr/bin/python3
"""Stands in for ssh: asks the same questions through SSH_ASKPASS, then opens the port."""
import os, re, socket, subprocess, sys, time
mode = os.environ.get("FAKE_MODE", "ok")
def ask(q):
    r = subprocess.run([os.environ["SSH_ASKPASS"], q], stdout=subprocess.PIPE)
    if r.returncode: sys.exit(255)
    return r.stdout.decode().rstrip("\n")
def die(m): print(m, file=sys.stderr); sys.exit(255)
if mode == "changed": die("WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!\nHost key verification failed.")
if mode == "trust" and ask("The authenticity of host can't be established.\nED25519 key fingerprint is: SHA256:abc+/9\nAre you sure you want to continue connecting (yes/no/[fingerprint])? ") != "yes": die("no")
if mode.startswith("slow"):   # hang up on the first connection, or on every one
    log = os.environ["FAKE_LOG"]
    open(log, "a").write("x")
    if mode == "slow-always" or os.path.getsize(log) == 1:
        ask("(user@vpn.esc.biu.ac.il) Password: ")
        if mode != "slow-password": ask("(user@vpn.esc.biu.ac.il) Verification code: ")
        die("Connection closed by 192.0.2.1 port 2222")
for attempt in range(3):
    pw = ask("(user@vpn.esc.biu.ac.il) Password: ")
    code = ask("(user@vpn.esc.biu.ac.il) Verification code: ")
    if pw == "p@ss wörd" and code == "123456": break
else: die("Permission denied (keyboard-interactive).")
if sys.argv[sys.argv.index("-l") + 1] != "test-user-oc": die("Permission denied: bad username form")
port = int(re.match(r"127\.0\.0\.1:(\d+):", sys.argv[sys.argv.index("-L") + 1]).group(1))
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", port)); s.listen(5); s.settimeout(0.5)
end = time.time() + (4 if mode == "drop" else 60)
while time.time() < end:
    try: c, _ = s.accept()
    except socket.timeout: continue
    if c.recv(64) and mode != "silent": c.sendall(bytes([3, 0, 0, 19]))
    c.close()
die("Connection to server closed.")
