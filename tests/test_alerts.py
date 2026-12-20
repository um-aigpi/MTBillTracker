"""Offline tests for app alerts: who gets what, message shape, and the send step end to end
(fake Supabase and fake push service; real encryption)."""
import os, sys, json, tempfile, sqlite3
from pathlib import Path
HERE = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(HERE))
import billwatch as bw, webpush

ok = True
def check(name, cond):
    global ok
    print(("PASS " if cond else "FAIL ") + name); ok &= bool(cond)

# --- who gets what
ch = lambda key, label, tribal, groups, det: {"key": key, "label": label, "title": "T " + label,
                                             "tribal": tribal, "groups": set(groups), "details": [det]}
changes = {"a": ch("a", "HB 1", "likely", ["consultation"], "Consultation removed"),
           "b": ch("b", "HB 2", "none", ["moves"], "Status changed"),
           "c": ch("c", "LC0003", "possible", ["flagged"], "Tribal interests possible"),
           "d": ch("d", "HB 4", "none", ["hearing"], "Hearing scheduled")}
roles = {"b": ["Shane Morigeau"], "d": ["Jacinda Morigeau"]}
plan = bw.plan_alerts(changes, {"u-default", "u-flagged", "u-jacinda", "u-nomoves"},
    {"u-flagged": {"watchlist": False, "members": [], "flagged": True, "kinds": ["flagged", "consultation"]},
     "u-jacinda": {"watchlist": False, "members": ["Jacinda Morigeau"], "flagged": False, "kinds": ["hearing", "moves"]},
     "u-nomoves": {"watchlist": True, "members": ["*"], "flagged": False, "kinds": ["consultation", "hearing"]}},
    {"a"}, lambda k: roles.get(k, []))
keys = lambda u: sorted(c["key"] for c in plan.get(u, []))
check("Default: watchlist plus every member's bills", keys("u-default") == ["a", "b", "d"])
check("Flagged-bills person gets flagged and consultation only", keys("u-flagged") == ["a", "c"])
check("One-member person gets only that member's bills", keys("u-jacinda") == ["d"])
check("Unticked change types are left out", keys("u-nomoves") == ["a", "d"])
check("Nobody hears about bills outside their choices", all("c" not in keys(u) for u in ("u-default", "u-jacinda", "u-nomoves")))

msgs = bw.alert_messages(plan["u-default"], "https://um-aigpi.github.io/MTBillTracker/")
check("Three or fewer bills: one notification each, linked to the bill",
      len(msgs) == 3 and msgs[0]["url"].endswith("?q=HB1") and msgs[0]["title"].startswith("HB 1:"))
many = [ch(str(n), f"HB {n}", "none", ["moves"], "x") for n in range(9)]
m2 = bw.alert_messages(many, "https://x/app")
check("More than three: one summary that opens the Alerts list",
      len(m2) == 1 and m2[0]["url"] == "https://x/app/?alerts=1" and "9 bills" in m2[0]["title"])

# --- end to end with a temporary database, fake Supabase, fake push service
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives import serialization
tmp = Path(tempfile.mkdtemp())
cfg = bw.load_config(HERE / "config.yaml") if hasattr(bw, "load_config") else None
cfg = cfg or {}
cfg["_data"], cfg["_site"] = tmp, tmp
pub, priv = webpush.new_vapid_keys()
cfg["alerts"] = {"enabled": True, "vapid_public_key": pub, "contact": "mailto:t@umontana.edu"}
cfg["review"] = {"supabase_url": "https://x.supabase.co", "supabase_anon_key": "sb_publishable_x"}
cfg["push"] = {"app_url": "https://um-aigpi.github.io/MTBillTracker/"}
os.environ["VAPID_PRIVATE_KEY"] = priv; os.environ["SUPABASE_SECRET_KEY"] = "sb_secret_test"
db = bw.connect(cfg)
db.execute("INSERT INTO items(key,lc,bill_number,title,sponsor) VALUES ('k1','LC0001','HB 7','Water rights','Morigeau, Shane (D)')")
db.execute("INSERT INTO analysis(key,tribal) VALUES ('k1','likely')")
bw.add_event(db, "k1", "status_change", "Old change before alerts started")
db.commit()

dev = ec.generate_private_key(ec.SECP256R1())
dev_pub = webpush.b64u(dev.public_key().public_bytes(serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint))
DB = {"push_subscriptions": [{"endpoint": "https://push.example/ok", "user_id": "u1", "p256dh": dev_pub, "auth": webpush.b64u(os.urandom(16))},
                             {"endpoint": "https://push.example/gone", "user_id": "u1", "p256dh": dev_pub, "auth": webpush.b64u(os.urandom(16))},
                             {"endpoint": "https://push.example/stranger", "user_id": "u-unapproved", "p256dh": dev_pub, "auth": webpush.b64u(os.urandom(16))}],
      "people": [{"user_id": "u1", "role": "maic"}], "alert_prefs": [], "maic_watch": [],
      "maic_members": [{"name": "Shane Morigeau", "match_names": None}]}
deleted, posted = [], []
class Resp:
    def __init__(s, code, data=None): s.status_code, s._d = code, data
    def json(s): return s._d
    def raise_for_status(s): pass
class FakeSession:
    def __init__(s): s.headers = {}
    def get(s, url, params=None, headers=None, timeout=None):
        return Resp(200, DB[url.rsplit("/", 1)[1]])
    def delete(s, url, params=None, timeout=None): deleted.append(params)
    def post(s, url, data=None, headers=None, timeout=None):
        posted.append((url, headers)); return Resp(410 if url.endswith("gone") else 201)
bw.requests.Session = FakeSession
bw.requests.get = lambda url, params=None, headers=None, timeout=None: Resp(200, DB["maic_members"])

check("First run records a starting point and sends nothing", bw.send_app_alerts(cfg, db) == 0 and not posted)
bw.add_event(db, "k1", "consultation_removed", "Consultation language removed in amendment 1"); db.commit()
sent = bw.send_app_alerts(cfg, db)
check("Sends to the approved person's working device", sent == 1 and any(u.endswith("/ok") for u, _ in posted))
check("Never sends to someone without approved access", not any(u.endswith("/stranger") for u, _ in posted))
check("Removes a device the push service says is gone", deleted == [{"endpoint": "eq.https://push.example/gone"}])
h = posted[0][1]
check("Encrypted and signed the standard way", h["Content-Encoding"] == "aes128gcm" and h["Authorization"].startswith("vapid t=") and h["Authorization"].endswith("k=" + pub))
posted.clear()
check("The same changes are never sent twice", bw.send_app_alerts(cfg, db) == 0 and not posted)
# --- test notification: admins only, clear report
DB["people"] = [{"user_id": "u1", "role": "maic"}, {"user_id": "u-admin", "role": "admin"}]
DB["push_subscriptions"] = [{"endpoint": "https://push.example/ok", "user_id": "u1", "p256dh": dev_pub, "auth": webpush.b64u(os.urandom(16))},
                            {"endpoint": "https://push.example/admin-phone", "user_id": "u-admin", "p256dh": dev_pub, "auth": webpush.b64u(os.urandom(16))},
                            {"endpoint": "https://push.example/admin-gone", "user_id": "u-admin", "p256dh": dev_pub, "auth": webpush.b64u(os.urandom(16))}]
posted.clear(); deleted.clear()
import io, contextlib
out = io.StringIO()
with contextlib.redirect_stdout(out):
    n = bw.send_test_alert(cfg)
log = out.getvalue()
check("Test alert goes only to admins' devices", n == 1 and {u.rsplit("/",1)[1] for u, _ in posted} == {"admin-phone", "admin-gone"})
check("Test alert explains a dead device and removes it", "1 device(s) got 410" in log and deleted == [{"endpoint": "eq.https://push.example/admin-gone"}])
DB["push_subscriptions"] = [s for s in DB["push_subscriptions"] if s["user_id"] != "u-admin"]
out = io.StringIO()
with contextlib.redirect_stdout(out):
    bw.send_test_alert(cfg)
check("With no admin device, it says how to turn notifications on", "no admin has turned on notifications" in out.getvalue())
os.environ.pop("SUPABASE_SECRET_KEY")
check("Without the secret key it skips quietly", bw.send_app_alerts(cfg, db) == 0)
sys.exit(0 if ok else 1)
