"""Uses the real app like a person would: opens it, sends to it from the command line, reads its
window through Accessibility, and restarts it. Run it with `make e2e` (Scripts/e2e.sh).
Usage: python3 -I e2e.py <test copy of Chatter.app> <its bundle ID> <its home folder> <compiled app.swift>"""
import json, os, subprocess, sys, time

APP, BUNDLE_ID, HOME, TOOL = sys.argv[1:]
CHATS = f"{HOME}/Library/Application Support/Chatter/chats.json"
SCREENSHOTS = os.environ.get("CHATTER_E2E_SCREENSHOTS")

def app(action): return subprocess.run([TOOL, BUNDLE_ID, action], capture_output=True, text=True, timeout=30).stdout.splitlines()
def shows(*texts):
    """Every text is in the window, each as a whole line."""
    return set(texts) <= set(app("text"))

def send(chat, message):
    """Runs `Chatter send` from the test copy. Returns whether it succeeded."""
    result = subprocess.run([f"{APP}/Contents/MacOS/Chatter", "send", "--chat", chat, message],
                            env=os.environ | {"CFFIXED_USER_HOME": HOME}, capture_output=True, text=True, timeout=60)
    if result.returncode: print(result.stderr)
    return result.returncode == 0

def saved():
    """Each saved chat's name, with its messages as (role, text, status)."""
    with open(CHATS) as file:
        return {chat["name"]: [(m["role"], m["content"], m["status"]) for m in chat["messages"]] for chat in json.load(file)}

def wait_until(condition, timeout):
    deadline = time.time() + timeout
    while True:
        try: result = condition()
        except (OSError, ValueError, KeyError): result = False  # Not saved yet.
        if result or time.time() > deadline: return bool(result)
        time.sleep(0.1)

failed = 0
def check(name, condition, timeout=20):
    global failed
    if wait_until(condition, timeout):
        print(f"PASS {name}")
        return True
    failed += 1
    print(f"FAIL {name}\n  running: {app('pids')}\n  the window shows: {app('text')}")
    if SCREENSHOTS: subprocess.run(["screencapture", "-x", f"{SCREENSHOTS}/failure-{failed}.png"])
    return False

def open_app(): subprocess.run(["open", APP], check=True)

def quit_app():
    app("quit")
    if not check("the app quits", lambda: not app("pids")): sys.exit(1)

FIRST = [("user", "First question", "complete"), ("assistant", "First answer", "complete")]
SECOND = [("user", "Second question", "complete"), ("assistant", "Second answer", "complete")]

open_app()
# Stops here otherwise: nothing may be sent to an app that has someone's real chats.
if not check("the app opens and shows its window, with no chats", lambda: shows("No chats yet", "What can I help with?"), 60): sys.exit(1)

running = app("pids")
check("send works with the app open", lambda: send("While open", "First question"), 0)
check("the message shows in the app that was open", lambda: shows("While open", "First question") and app("pids") == running)
check("the reply arrives and shows", lambda: shows("First answer"))
check("the chat is saved", lambda: saved() == {"While open": FIRST})

quit_app()
open_app()
check("the chat is back after a restart, still open", lambda: shows("While open", "First question", "First answer"))

quit_app()
check("send works with the app closed", lambda: send("While closed", "Second question"), 0)
check("the app starts and shows the message and its reply", lambda: shows("While closed", "Second question", "Second answer"), 60)
check("both chats are saved", lambda: saved() == {"While open": FIRST, "While closed": SECOND})
quit_app()

print(f"{failed} FAILED" if failed else "ALL PASS")
sys.exit(1 if failed else 0)
