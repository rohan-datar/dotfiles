"""Duty curve for the P100 blower on the ARCTIC fan controller (ganymede).

Reads the GPU temperature from nvidia-smi and writes the blower's PWM duty to
the ARCTIC controller's hwmon sysfs (port 10). Every failure mode is loud:
telemetry loss, a stalled blower or a missing controller sets or keeps full
duty, and the unit exits so systemd restarts it and ntfy pages.

Curve from the slot-6 qualification (2026-12-10): a 40% knob aborted at 78 C
under sustained load, ~55% plateaued at 70-72 C, ~75% at 64-65 C, 100% at 61 C.
So this holds 25% at idle (up to 48 C), ramps to 100% by 72 C, and settles
around 65 C under sustained load. The OCSD bridge (chassis fans at GPU+15) and
the card's own thermal limits remain underneath as independent layers.
"""

import os
import socket
import subprocess
import sys
import time

HWMON_ROOT = os.environ.get("HWMON_ROOT", "/sys/class/hwmon")
HWMON_NAME = os.environ.get("HWMON_NAME", "arctic_fan")
PORT = int(os.environ.get("PWM_PORT", "10"))
NVIDIA_SMI = os.environ.get("NVIDIA_SMI", "nvidia-smi")
LOOP = float(os.environ.get("LOOP_SECONDS", "2"))
MIN_DUTY = 20.0  # %, anti-stall floor for the blower
# Temperature (C) -> duty (%), linear in between, clamped at both ends.
# 25% holds to 48 C: with a model resident in VRAM (llm/llama-server) the
# P100 idles in P0 at ~34 W and 43-44 C, which the old 40 C knee turned into
# ~30% duty at idle (2026-12-18).
CURVE = ((48, 25.0), (55, 45.0), (65, 70.0), (72, 100.0))
SMI_FAILURES = 10  # consecutive failed reads before giving up (restart + ntfy)
HWMON_FAILURES = 5  # consecutive missing-controller loops before giving up
STALL_LOOPS = 5  # consecutive stalled-RPM reads before giving up
SLEW_DOWN = 1.0  # max duty %/s the curve may fall; rises are immediate


def notify(message):
    path = os.environ.get("NOTIFY_SOCKET")
    if not path:
        return
    if path.startswith("@"):
        path = "\0" + path[1:]
    with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as sock:
        sock.connect(path)
        sock.send(message.encode())


def find_hwmon():
    for name in sorted(os.listdir(HWMON_ROOT)):
        try:
            with open(os.path.join(HWMON_ROOT, name, "name")) as handle:
                if handle.read().strip() == HWMON_NAME:
                    return os.path.join(HWMON_ROOT, name)
        except OSError:
            continue
    return None


def gpu_temperature():
    output = subprocess.check_output(
        [NVIDIA_SMI, "--query-gpu=temperature.gpu",
         "--format=csv,noheader,nounits"],
        stderr=subprocess.DEVNULL, timeout=4).decode().strip()
    value = int(output.splitlines()[0])
    if not 0 <= value <= 127:
        raise ValueError("implausible GPU temperature %d" % value)
    return value


def target_duty(temp):
    if temp <= CURVE[0][0]:
        return CURVE[0][1]
    for (t0, d0), (t1, d1) in zip(CURVE, CURVE[1:]):
        if temp <= t1:
            return d0 + (d1 - d0) * (temp - t0) / (t1 - t0)
    return CURVE[-1][1]


def main():
    duty = 100.0  # start loud; the first cool sample brings it down
    smi_misses = 0
    hwmon_misses = 0
    stall_loops = 0
    last_log = 0.0
    last_logged_duty = -1.0
    notify("READY=1\nSTATUS=gpu-fan-curve started")
    while True:
        started = time.monotonic()
        hwmon = find_hwmon()
        if hwmon is None:
            hwmon_misses += 1
            if hwmon_misses >= HWMON_FAILURES:
                sys.exit("ARCTIC controller not found in hwmon for %d loops"
                         % HWMON_FAILURES)
        else:
            hwmon_misses = 0
        try:
            temp = gpu_temperature()
            smi_misses = 0
            wanted = target_duty(temp)
        except Exception as error:
            smi_misses += 1
            wanted = 100.0  # fail loud while telemetry is unavailable
            print("nvidia-smi failed (%s); duty 100%%" % type(error).__name__,
                  file=sys.stderr, flush=True)
            if smi_misses >= SMI_FAILURES:
                sys.exit("nvidia-smi failed %d times in a row" % SMI_FAILURES)
            temp = None
        if wanted > duty:
            duty = wanted
        else:
            duty = max(wanted, duty - SLEW_DOWN * LOOP)
        duty = max(MIN_DUTY, min(100.0, duty))
        if hwmon:
            try:
                with open(os.path.join(hwmon, "pwm%d" % PORT), "w") as handle:
                    handle.write(str(round(duty * 255 / 100)))
            except OSError as error:
                print("pwm write failed: %s" % error, file=sys.stderr)
            try:
                with open(os.path.join(hwmon, "fan%d_input" % PORT)) as handle:
                    rpm = int(handle.read())
                if duty > 30.0 and rpm < 300:
                    stall_loops += 1
                else:
                    stall_loops = 0
                if stall_loops >= STALL_LOOPS:
                    path = os.path.join(hwmon, "pwm%d" % PORT)
                    with open(path, "w") as handle:
                        handle.write("255")
                    sys.exit("blower stalled at duty %.0f%% rpm %d"
                             % (duty, rpm))
            except (OSError, ValueError):
                pass
        if started - last_log >= 60 or abs(duty - last_logged_duty) >= 5:
            status = "%d C" % temp if temp is not None else "no telemetry"
            print("GPU %s, duty %.0f%%" % (status, duty), flush=True)
            last_log, last_logged_duty = started, duty
        notify("WATCHDOG=1")
        time.sleep(max(0.0, LOOP - (time.monotonic() - started)))


if __name__ == "__main__":
    main()
