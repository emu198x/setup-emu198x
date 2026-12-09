"""Checks the emulator ran the fixture: it must have stored 2 at 40000."""
import json
import sys

report = json.load(sys.stdin)
reads = [o["bytes"] for o in report["observations"] if o.get("kind") == "memory_read"]
if reads != [[2]]:
    sys.exit(f"expected the program to store 2 at 40000, read {reads}")
print("The program ran and stored 2 at 40000.")
