"""Check closing, reopening, stopping and rebooting on a disposable emulator."""
import os
import re
import subprocess
import sys
import time

APP = "org.hopferry.hopferry"
os.makedirs("screenshots", exist_ok=True)


def adb(*args, check=True):
    done = subprocess.run(["adb", *args], capture_output=True, text=True, timeout=180)
    if check and done.returncode:
        raise RuntimeError(f"adb {args}: {done.stdout}{done.stderr}")
    return done.stdout


def sh(command, check=True):
    return adb("shell", command, check=check)


def pid():
    return sh(f"pidof {APP}", check=False).strip()


def helping():
    return "isForeground=true" in sh(f"dumpsys activity services {APP}")


def task():
    found = re.search(rf"taskId=(\d+): {re.escape(APP)}/", sh("am stack list"))
    return found and found[1]


def on_screen():
    return f"{APP}/.MainActivity" in "".join(
        line for line in sh("dumpsys activity activities").splitlines()
        if "ResumedActivity" in line)


def until(what, test, seconds=60):
    end = time.time() + seconds
    while time.time() < end:
        if test():
            print("OK:", what, flush=True)
            return
        time.sleep(1)
    raise AssertionError(what)


def stays(what, test, seconds=12):
    end = time.time() + seconds
    while time.time() < end:
        assert test(), what
        time.sleep(1)
    print("OK:", what, flush=True)


def launch():
    sh(f"am start -W -n {APP}/.MainActivity")
    until("app is on screen", on_screen)


def picture(name):
    time.sleep(6)
    with open(f"screenshots/{name}.png", "wb") as out:
        subprocess.run(["adb", "exec-out", "screencap", "-p"], stdout=out, check=True, timeout=60)


def root():
    adb("root", check=False)
    time.sleep(3)
    adb("wait-for-device")


def relay_connections():
    # Secure web connections that belong to the app and are fully open.
    uid = re.search(r"uid:(\d+)", sh(f"pm list packages -U {APP}"))[1]
    count = 0
    for line in (sh("cat /proc/net/tcp") + sh("cat /proc/net/tcp6", check=False)).splitlines():
        part = line.split()
        if len(part) > 7 and part[7] == uid and part[3] == "01" and part[2].endswith(":01BB"):
            count += 1
    return count


def mobile_data():
    return any("Transports: CELLULAR" in line and "VALIDATED" in line and "CONNECTED" in line
               for line in sh("dumpsys connectivity").splitlines() if "NetworkAgentInfo" in line)


def metered(wifi, value):
    # The command reports failure even when it works, so read the setting back.
    sh(f"cmd netpolicy set metered-network '{wifi}' {value}", check=False)
    until(f"Wi-Fi marked metered={value}",
          lambda: f"{wifi};{value}" in sh("cmd netpolicy list wifi-networks"), 10)


def crash_free():
    log = adb("logcat", "-d", "-b", "main,crash")
    bad = [x for x in log.splitlines() if "FATAL EXCEPTION" in x or "Fatal signal" in x
           or "E/flutter" in x or " E flutter" in x]
    assert not bad, "\n".join(bad[:20])
    print("OK: no crashes or Flutter errors", flush=True)


def main():
    root()
    adb("install", "-g", sys.argv[1])
    launch()
    until("helping while open", helping)
    until("the scanner ran", lambda: "SCANNER: true null" in adb("logcat", "-d"), 90)
    picture("1-open")
    first = pid()

    until("connected to relays over Wi-Fi", lambda: relay_connections() >= 2, 90)
    # Android's own name for the saved network, which can include its type.
    listed = sh("cmd netpolicy list wifi-networks", check=False)
    wifi = listed.strip().splitlines()[0].rsplit(";", 1)[0].strip()
    metered(wifi, "true")
    until("metered Wi-Fi closes every relay", lambda: relay_connections() == 0, 30)
    metered(wifi, "false")
    until("ordinary Wi-Fi connects again", lambda: relay_connections() >= 2, 90)
    sh("svc data enable")
    sh("svc wifi disable")
    until("leaving Wi-Fi closes every relay", lambda: relay_connections() == 0, 30)
    until("the phone has working mobile data", mobile_data, 90)
    stays("mobile data is never used", lambda: relay_connections() == 0, 40)
    sh("svc wifi enable")
    until("back on Wi-Fi", lambda: relay_connections() >= 2, 120)
    crash_free()

    sh(f"am stack remove {task()}")
    until("the app was swiped away", lambda: not task())
    stays("still helping after closing", lambda: pid() == first and helping())
    launch()
    assert pid() == first, "Reopening restarted the engine"
    picture("2-reopened")
    crash_free()

    sh(f"am startservice -n {APP}/.RelayService -a {APP}.STOP")
    until("Stop ends helping and closes the app", lambda: not helping() and not task())
    launch()
    until("helping again after reopening", helping)
    picture("3-after-stop")
    crash_free()

    adb("reboot")
    time.sleep(15)
    adb("wait-for-device")
    until("rebooted", lambda: sh("getprop sys.boot_completed", check=False).strip() == "1", 240)
    root()
    until("helping after a reboot without opening the app", helping, 180)
    stays("quiet start keeps running", lambda: bool(pid()) and helping() and not task())
    sh("input keyevent 82", check=False)
    launch()
    picture("4-after-reboot")
    crash_free()

    # Turn the choice off. Closing must then stop everything, as before.
    path = sh(f"find /data/data/{APP} -name settings.json").strip()
    assert path, "Missing saved choices"
    sh(f"am startservice -n {APP}/.RelayService -a {APP}.STOP")
    until("stopped", lambda: not helping() and not task())
    sh(f"""sed -i 's/"background":true/"background":false/' {path}""")
    launch()
    until("helping while open", helping)
    time.sleep(5)
    sh(f"am stack remove {task()}")
    until("closing stops helping when the choice is off", lambda: not helping())
    crash_free()


try:
    main()
finally:
    with open("screenshots/logcat.txt", "w") as out:
        out.write(adb("logcat", "-d", check=False))
