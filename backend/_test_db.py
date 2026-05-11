"""Quick diagnostic: test Neon DB + balance fetch"""
from dotenv import load_dotenv
import os
load_dotenv()

from sqlalchemy import create_engine, text

DB_URL = os.getenv("DATABASE_URL")
print(f"DB URL: {DB_URL[:50]}...")

e = create_engine(DB_URL, connect_args={"connect_timeout": 10})
conn = e.connect()

# Check columns
cols = conn.execute(text(
    "SELECT column_name FROM information_schema.columns WHERE table_name='charging_sessions'"
)).fetchall()
print(f"Columns: {[c[0] for c in cols]}")

# Row count
rows = conn.execute(text("SELECT count(*) FROM charging_sessions")).fetchone()
print(f"Row count: {rows[0]}")

# Recent rows
sample = conn.execute(text(
    "SELECT id, device_id, status, payment_pol, tx_hash, energy_kwh FROM charging_sessions ORDER BY id DESC LIMIT 5"
)).fetchall()
print("Recent rows:")
for r in sample:
    print(f"  {r}")

conn.close()
print("\nDone - DB is reachable and has data above.")
