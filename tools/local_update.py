#!/usr/bin/env python3
"""Provera oglasa sa običnog računara (bez GitHub runnera): isto što radi azuriranje.yml.
Pokreće ga zakazani zadatak (Windows Task Scheduler) iz klona repoa:  python tools/local_update.py [--force]

1. preuzme najnoviji main,
2. preskoči ako je neki računar već proverio oglase u poslednjih MIN_GAP minuta (više računara, jedna provera),
3. scrape.py -> update.py (PDF liste i sajt),
4. commit "Provera oglasa ..." i push (do 3 pokušaja, kao u workflow-u).
Sve piše u ../log.txt (pored foldera repo)."""
import datetime, os, platform, shutil, subprocess, sys, tempfile, time

MIN_GAP = 100 * 60  # sekundi
REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOG = os.path.join(os.path.dirname(REPO), "log.txt")
NAME = os.environ.get("COMPUTERNAME") or platform.node() or "racunar"


def log(*a):
    line = datetime.datetime.now().strftime("%d.%m.%Y %H:%M:%S ") + " ".join(str(x) for x in a)
    print(line, flush=True)
    try:
        if os.path.exists(LOG) and os.path.getsize(LOG) > 500_000:
            os.replace(LOG, LOG + ".old")
        with open(LOG, "a", encoding="utf-8") as f:
            f.write(line + "\n")
    except OSError:
        pass


def git(*args, check=True):
    r = subprocess.run(["git", *args], cwd=REPO, capture_output=True, text=True, encoding="utf-8", errors="replace")
    if check and r.returncode != 0:
        raise RuntimeError("git " + " ".join(args) + ": " + (r.stderr or r.stdout).strip()[-400:])
    return r.stdout.strip()


def main():
    force = "--force" in sys.argv
    os.environ["PYTHONUTF8"] = "1"
    git("fetch", "-q", "origin", "main")
    git("reset", "-q", "--hard", "origin/main")  # ovaj klon služi samo za proveru; nema svojih izmena

    last = git("log", "-1", "--format=%ct", "--grep=Provera oglasa", "origin/main", check=False)
    if not force and last.isdigit() and time.time() - int(last) < MIN_GAP:
        log(f"preskočeno: oglasi su provereni pre {int((time.time() - int(last)) / 60)} min")
        return 0

    work = tempfile.mkdtemp(prefix="cardealer-rad-")
    try:
        py = sys.executable
        r = subprocess.run([py, os.path.join(REPO, "tools", "scrape.py"), work], cwd=REPO)
        if r.returncode != 0:
            log("Polovni automobili nisu mogli da se učitaju, ništa nije menjano (kod", r.returncode, ")")
            return 1
        env = dict(os.environ)
        qr = os.environ.get("QR_LIB") or os.path.join(os.path.dirname(REPO), "qr", "node_modules", "qrcode-terminal", "vendor", "QRCode")
        env["QR_LIB"] = qr.replace("\\", "/")
        r = subprocess.run([py, os.path.join(REPO, "tools", "update.py"), work], cwd=REPO, env=env)
        report = ""
        try:
            report = open(os.path.join(work, "report.md"), encoding="utf-8").read().strip()
        except OSError:
            pass
        if r.returncode != 0:
            log("poređenje nije uspelo (kod", r.returncode, ")", report[:500])
            return 1
        log("izveštaj:", report.replace("\n", " | ")[:800])

        git("add", "-A", "index.html", "data", "pdf", "logo.png", "manifest.webmanifest", "sw.js", "icon-192.png", "icon-512.png", "favicon.ico")
        if not git("status", "--porcelain", "--", "index.html", "data", "pdf"):
            log("nema izmena za objavu")
            return 0
        kad = datetime.datetime.now().strftime("%d.%m.%Y. %H:%M")
        git("-c", "user.name=CAR DEALER liste", "-c", "user.email=actions@users.noreply.github.com",
            "commit", "-q", "-m", f"Provera oglasa {kad} ({NAME})")
        for i in range(3):
            try:
                git("pull", "-q", "--rebase", "-X", "theirs", "origin", "main")
                git("push", "-q", "origin", "HEAD:main")
                log("objavljeno")
                return 0
            except RuntimeError as e:
                log("objava pokušaj", i + 1, "nije uspela:", e)
                git("rebase", "--abort", check=False)
                time.sleep(10)
        return 1
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:  # zakazani zadatak nema prozor: sve ide u log
        log("greška:", e)
        sys.exit(1)
