#!/usr/bin/env python3
"""Wait until a thread that this one launched stops with an error, say which, and exit.

Run it in the background: its exit wakes the coordinator. It only reads T3's database, no model.
Usage: watch-stopped.py [SINCE]   (SINCE: the time a previous run printed; default: now)
"""
import datetime
import os
import sqlite3
import sys
import time

QUERY = """
select r.completed_at, t.thread_id, t.title,
       json_extract(t.payload_json, '$.limitRecovery.resetAt')
from orchestration_v2_projection_runs r
join orchestration_v2_projection_threads t on t.thread_id = r.thread_id
where r.status = 'failed' and r.completed_at > ?
  and json_extract(t.payload_json, '$.launchedFrom.threadId') = ?
  and r.ordinal = (select max(ordinal) from orchestration_v2_projection_runs where thread_id = r.thread_id)
order by r.completed_at
"""


def main():
    me = os.environ.get("T3CODE_THREAD_ID")
    if not me:
        sys.exit("T3CODE_THREAD_ID isn't set: run this from a T3 Code thread")
    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z")
    since = sys.argv[1] if len(sys.argv) > 1 else now
    home = os.environ.get("T3CODE_HOME") or os.path.expanduser("~/.t3")
    path = os.path.join(home, "userdata", "statev2.sqlite")
    failures = 0
    found = False
    while True:
        try:
            db = sqlite3.connect(f"file:{path}?mode=ro", uri=True, timeout=5)
            try:
                rows = db.execute(QUERY, (since, me)).fetchall()
            finally:
                db.close()
            failures = 0
        except sqlite3.Error as error:
            # A busy database passes; a T3 update that changed it doesn't.
            failures += 1
            if failures == 5:
                sys.exit(f"Can't read T3's database ({error}): use the 15 minute check instead")
            rows = []
        if rows and found:
            for _, thread, title, reset in rows:
                why = f"out of quota until {reset}" if reset else "with an error"
                print(f'Stopped, {why}: "{title}" ({thread})')
            print(f"Watch on with: watch-stopped.py {rows[-1][0]}")
            return
        found = bool(rows)  # T3 writes that it was the quota a few seconds after the failure
        time.sleep(float(os.environ.get("WATCH_EVERY", "5")))


main()
