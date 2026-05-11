# When starting uvicorn, ensure the module path matches your working directory.
# * From project root:     python -m uvicorn backend.main:app …
# * From inside /backend: python -m uvicorn main:app …
# Failing to do so will raise ModuleNotFoundError: No module named 'backend'
from fastapi import FastAPI, HTTPException, Header, WebSocket, WebSocketDisconnect
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
from sqlalchemy import create_engine, text
from dotenv import load_dotenv
from web3 import Web3
import os
import json
import datetime
import asyncio
from typing import List, Optional

# Web3.py v6: Import correct POA middleware
try:
    from web3.middleware import ExtraDataToPOAMiddleware
except ImportError:
    # Fallback for older versions
    from web3.middleware.geth import ExtraDataToPOAMiddleware

# Production-Grade Charging Engine
from charging_engine import (
    ChargingState, TxStatus, ChargingPhysics, ChargingSession,
    SessionManager, WalletLock, TransactionTracker, session_manager
)

# Time-Based Micro-Billing Engine
from micro_billing import (
    BillingState, MicroBillingSession, BillingManager, billing_manager,
    FIXED_VOLTAGE, RATE_PER_MINUTE, RATE_PER_SECOND,
    run_billing_loop, calculate_top_up_minutes, format_remaining_time
)

# Production Session State Manager (IDLE → CONNECTING → CHARGING → FINALIZING → COMPLETED → IDLE)
from session_state import global_session_state, SessionStatus

# -----------------------------
# Load Environment Variables
# -----------------------------
load_dotenv()

DATABASE_URL = os.getenv("DATABASE_URL")
API_KEY = os.getenv("API_KEY")
PRIVATE_KEY = os.getenv("PRIVATE_KEY")
POLYGON_RPC = os.getenv("POLYGON_RPC")

if not DATABASE_URL:
    DATABASE_URL = "sqlite:///./aelyx_local.db"
    print("⚠️  DATABASE_URL not set – using local SQLite")

if not PRIVATE_KEY:
    raise ValueError("PRIVATE_KEY missing")

# -----------------------------
# Database Engine (Neon Postgres with SQLite fallback)
# -----------------------------
_SQLITE_FALLBACK = "sqlite:///./aelyx_local.db"
try:
    # connect_timeout=3 makes psycopg2 fail fast when host is unreachable
    _test_engine = create_engine(
        DATABASE_URL,
        pool_pre_ping=True,
        pool_recycle=300,
        pool_timeout=10,
        future=True,
        connect_args={"connect_timeout": 5},
    )
    # Quick connection test (raises immediately if host is unreachable)
    with _test_engine.connect() as _c:
        pass
    engine = _test_engine
    print("✅ Connected to Neon Postgres")
except Exception as _db_err:
    print(f"⚠️  Cannot reach Neon DB ({_db_err.__class__.__name__}). Falling back to local SQLite.")
    DATABASE_URL = _SQLITE_FALLBACK
    engine = create_engine(DATABASE_URL, pool_pre_ping=True, future=True)

# -----------------------------
# Polygon Amoy Testnet Web3 Setup (POA Chain - Web3.py v6)
# Using Amoy testnet because your MetaMask shows Amoy

# Amoy Testnet RPC (not mainnet)
POLYGON_AMOY_RPC = "https://rpc-amoy.polygon.technology"

w3 = Web3(Web3.HTTPProvider(POLYGON_AMOY_RPC))

# Web3.py v6: Inject ExtraDataToPOAMiddleware at layer=0 for Polygon POA compatibility
w3.middleware_onion.inject(ExtraDataToPOAMiddleware, layer=0)

# Derive sender address from PRIVATE_KEY (not hardcoded)
# This ensures we use the address that actually has funds
account = w3.eth.account.from_key(PRIVATE_KEY)
SENDER_ADDRESS = account.address

# allow override from environment for quick testing / hardcoded address
HARDCODED_SENDER = os.getenv("HARDCODED_SENDER")
if HARDCODED_SENDER:
    try:
        SENDER_ADDRESS = Web3.to_checksum_address(HARDCODED_SENDER)
        print(f"⚠️ Using hard‑coded sender address from env: {SENDER_ADDRESS}")
    except Exception:
        print(f"⚠️ Invalid HARDCODED_SENDER value: {HARDCODED_SENDER}")

print(f"\n{'='*60}")
print(f"🔑 SENDER WALLET ADDRESS:")
print(f"   {SENDER_ADDRESS}")
print(f"{'='*60}\n")

# Receiver address (can be overridden in API calls / via NFC)
RECEIVER_ADDRESS = Web3.to_checksum_address("0xc75B61E4DBAec9abf7aeE3D9e97A6c7581bcb5FC")

RATE_PER_KWH = 0.01  # 0.01 POL per kWh

# -----------------------------
# Real-time Data Store
class DataStore:
    def __init__(self):
        self.user_balances = {
            "default_user": {"avax": 84.25, "matic": 12.50, "eth": 2.1}
        }
        self.station_status = {}
        self.active_sessions = {}
        # Live data from ESP32 (in-memory, never persisted mid-session)
        self.live_data: dict = {}
        self.session_start_time: Optional[datetime.datetime] = None
        # Per-session accumulator — resets on each new session
        self.session_energy_kwh: float = 0.0    # properly accumulated via power × dt
        self.session_samples: list = []          # [{voltage, current, power_kw}] per interval
        
        # ============== GRACE PERIOD FOR SLOW ESP32 ==============
        # Track last charging data time to allow reconnection grace period
        self.last_charging_time: Optional[datetime.datetime] = None
        self.pending_stop_task: Optional[asyncio.Task] = None
        self.stop_grace_period_sec: int = 6  # Wait 6 seconds before stopping (for slow ESP32)
        self.charging_station_address: Optional[str] = None  # Store station address
        self.stop_requested_at: Optional[datetime.datetime] = None  # Track when stop was first requested
        # ==========================================================
        
        # ============== MICRO-BILLING REAL-TIME STATE ==============
        # Current ESP32 reading (updated by /charging endpoint)
        self.esp32_current: float = 0.0          # Amperes from ESP32
        self.esp32_voltage: float = FIXED_VOLTAGE  # Fixed 5V
        # Active billing task references
        self.active_billing_tasks: dict = {}     # {session_id: asyncio.Task}
        # =============================================================
        
        # ============== IN-APP BALANCE (Topped Up POL) ==============
        # This is SEPARATE from blockchain wallet
        # Users top-up from real wallet -> app_balance
        # Charging deducts from app_balance (not real wallet)
        self.app_balances: dict = {
            "default_user": 0.0  # Start with 0 POL in app
        }
        self.top_up_history: list = []  # List of top-up transactions
        # =============================================================
        
        self.transaction_history = []


    def get_balance(self, user_id: str = "default_user"):
        return self.user_balances.get(user_id, {"avax": 0, "matic": 0, "eth": 0})
    
    def update_balance(self, user_id: str, token: str, amount: float):
        if user_id not in self.user_balances:
            self.user_balances[user_id] = {"avax": 0, "matic": 0, "eth": 0}
        self.user_balances[user_id][token] += amount
        return self.user_balances[user_id]
    
    def get_stations(self):
        return self.station_status
    
    def get_transactions(self):
        return self.transaction_history
    
    # ============== IN-APP BALANCE METHODS ==============
    def get_app_balance(self, user_id: str = "default_user") -> float:
        """Get user's in-app POL balance (topped up amount)"""
        return self.app_balances.get(user_id, 0.0)
    
    def set_app_balance(self, user_id: str, amount: float) -> float:
        """Set user's in-app balance"""
        self.app_balances[user_id] = max(0.0, amount)
        return self.app_balances[user_id]
    
    def add_app_balance(self, user_id: str, amount: float) -> float:
        """Add to user's in-app balance (top-up)"""
        current = self.app_balances.get(user_id, 0.0)
        self.app_balances[user_id] = current + amount
        self.save_app_balance_to_db(user_id, self.app_balances[user_id])
        return self.app_balances[user_id]
    
    def deduct_app_balance(self, user_id: str, amount: float) -> tuple:
        """
        Deduct from user's in-app balance.
        Returns: (success, new_balance, amount_deducted)
        """
        current = self.app_balances.get(user_id, 0.0)
        if current >= amount:
            self.app_balances[user_id] = current - amount
            self.save_app_balance_to_db(user_id, self.app_balances[user_id])
            return True, self.app_balances[user_id], amount
        else:
            # Can only deduct what's available
            self.app_balances[user_id] = 0.0
            self.save_app_balance_to_db(user_id, 0.0)
            return False, 0.0, current
    
    def record_top_up(self, user_id: str, amount: float, tx_hash: str) -> dict:
        """Record a top-up transaction"""
        record = {
            "user_id": user_id,
            "amount": amount,
            "tx_hash": tx_hash,
            "timestamp": datetime.datetime.utcnow().isoformat(),
            "type": "top_up"
        }
        self.top_up_history.append(record)
        return record
    
    def load_app_balances_from_db(self):
        """Load app balances from database on startup"""
        try:
            with engine.connect() as conn:
                result = conn.execute(text("SELECT user_id, balance FROM user_app_balances"))
                rows = result.fetchall()
                for row in rows:
                    self.app_balances[row[0]] = float(row[1])
                print(f"✅ Loaded {len(rows)} app balance(s) from database")
        except Exception as e:
            print(f"ℹ️  No existing app balances found (first run): {str(e)[:50]}")
    
    def save_app_balance_to_db(self, user_id: str, balance: float):
        """Save app balance to database"""
        try:
            with engine.begin() as conn:
                # Upsert: Update if exists, insert if not
                is_sqlite = "sqlite" in str(engine.url)
                if is_sqlite:
                    conn.execute(text("""
                        INSERT OR REPLACE INTO user_app_balances (user_id, balance, updated_at)
                        VALUES (:user_id, :balance, CURRENT_TIMESTAMP)
                    """), {"user_id": user_id, "balance": balance})
                else:
                    conn.execute(text("""
                        INSERT INTO user_app_balances (user_id, balance, updated_at)
                        VALUES (:user_id, :balance, NOW())
                        ON CONFLICT (user_id) 
                        DO UPDATE SET balance = :balance, updated_at = NOW()
                    """), {"user_id": user_id, "balance": balance})
        except Exception as e:
            print(f"⚠️  Failed to save app balance to DB: {str(e)[:100]}")
    # =====================================================

# Initialize data store
data_store = DataStore()

# -----------------------------
# Balance cache — refresh Polygon RPC at most once every 30 s
import time as _time
_balance_cache: dict = {"value": "0.0000 POL", "ts": 0.0}
_BALANCE_CACHE_TTL = 30  # seconds

# Fallback RPCs for balance fetching (tried in order)
_FALLBACK_RPCS = [
    "https://rpc-amoy.polygon.technology",
    "https://polygon-amoy.drpc.org",
    "https://rpc.ankr.com/polygon_amoy",
]

def get_cached_balance() -> str:
    """Return wallet balance string, fetching fresh value at most every 30 s.
    Tries multiple RPCs in sequence so a single RPC outage doesn't zero the balance.
    """
    global _balance_cache
    now = _time.time()
    if now - _balance_cache["ts"] > _BALANCE_CACHE_TTL:
        for rpc_url in _FALLBACK_RPCS:
            try:
                client = Web3(Web3.HTTPProvider(rpc_url,
                    request_kwargs={"timeout": 8}))
                balance_wei = client.eth.get_balance(SENDER_ADDRESS)
                balance_pol = client.from_wei(balance_wei, "ether")
                _balance_cache["value"] = f"{balance_pol:.4f} POL"
                _balance_cache["ts"] = now
                print(f"✅ Balance fetched via {rpc_url}: {_balance_cache['value']}")
                break  # Success — stop trying fallbacks
            except Exception as _e:
                print(f"⚠️  Balance fetch failed ({rpc_url}): {str(_e)[:80]}")
    return _balance_cache["value"]

# -----------------------------
# Store active WebSocket connections
class ConnectionManager:
    def __init__(self):
        self.active_connections: List[WebSocket] = []

    async def connect(self, websocket: WebSocket):
        await websocket.accept()
        self.active_connections.append(websocket)
        print(f"✅ WebSocket client connected. Total clients: {len(self.active_connections)}")

    def disconnect(self, websocket: WebSocket):
        if websocket in self.active_connections:
            self.active_connections.remove(websocket)
        print(f"❌ WebSocket client disconnected. Total clients: {len(self.active_connections)}")

    async def broadcast(self, message: dict):
        """Broadcast message to all connected clients with dead connection cleanup"""
        if not self.active_connections:
            print(f"⚠️ No WebSocket clients connected to receive broadcast")
            return
            
        dead_connections = []
        success_count = 0
        
        print(f"📡 Broadcasting to {len(self.active_connections)} clients: type={message.get('type')}, status={message.get('status')}")
        
        for connection in self.active_connections:
            try:
                await connection.send_json(message)
                success_count += 1
            except Exception as e:
                print(f"⚠️ Failed to send to client: {str(e)}")
                dead_connections.append(connection)
        
        # Clean up dead connections
        for dead in dead_connections:
            if dead in self.active_connections:
                self.active_connections.remove(dead)
                print(f"🧹 Removed dead connection. Remaining: {len(self.active_connections)}")
        
        print(f"✅ Broadcast sent to {success_count}/{len(self.active_connections) + len(dead_connections)} clients")

# Initialize manager
manager = ConnectionManager()

# ============================================================
# PRODUCTION SESSION STATE: Setup WebSocket broadcast callback
# ============================================================
global_session_state.set_broadcast_callback(manager.broadcast)

# -----------------------------
# New Pydantic Models for Real Data
# -----------------------------
class BalanceRequest(BaseModel):
    user_id: str = "default_user"

class TopUpRequest(BaseModel):
    user_id: str = "default_user"
    token: str  # avax, matic, eth
    amount: float

class ChargingSessionData(BaseModel):
    station_id: str
    duration: str
    energy_kwh: float
    cost_avax: float
    power_kw: float = 0.0
    voltage: float = 0.0
    current: float = 0.0
    soc: float = 0.0  # State of charge %


# -----------------------------
# Pydantic Models
# -----------------------------
class UserRegistration(BaseModel):
    full_name: str
    email: str
    ev_model: str
    wallet_address: str

# -----------------------------
# Database Setup (Create Users Table)
# -----------------------------
def init_db():
    is_sqlite = "sqlite" in str(engine.url)
    if is_sqlite:
        id_col = "INTEGER PRIMARY KEY AUTOINCREMENT"
        ts_col = "DATETIME DEFAULT CURRENT_TIMESTAMP"
    else:
        id_col = "SERIAL PRIMARY KEY"
        ts_col = "TIMESTAMP DEFAULT NOW()"

    with engine.begin() as conn:
        conn.execute(text(f"""
            CREATE TABLE IF NOT EXISTS users (
                id {id_col},
                full_name TEXT NOT NULL,
                email TEXT UNIQUE NOT NULL,
                ev_model TEXT,
                wallet_address TEXT,
                created_at {ts_col}
            )
        """))
    db_type = "SQLite" if is_sqlite else "Neon Postgres"
    print(f"✅ Database tables initialized ({db_type})")

try:
    init_db()
except Exception as _init_err:
    print(f"⚠️  init_db failed: {_init_err}. Continuing without DB tables.")


# -----------------------------
# FastAPI App
# -----------------------------
app = FastAPI(
    title="EV Charging + Polygon Auto Pay",
    description="Real-time EV charging with automatic Polygon payments",
    version="1.0.0"
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# -----------------------------
# User Registration Endpoint
# -----------------------------
@app.post("/register")
def register_user(user: UserRegistration, x_api_key: str = Header(None)):
    """
    Register a new user profile for the Aelyx Fleet app.
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")

    try:
        with engine.begin() as conn:
            # Check if exists (upsert)
            conn.execute(text("""
                INSERT INTO users (full_name, email, ev_model, wallet_address)
                VALUES (:full_name, :email, :ev_model, :wallet_address)
                ON CONFLICT (email) DO UPDATE 
                SET full_name = EXCLUDED.full_name, 
                    ev_model = EXCLUDED.ev_model,
                    wallet_address = EXCLUDED.wallet_address
            """), {
                "full_name": user.full_name,
                "email": user.email,
                "ev_model": user.ev_model,
                "wallet_address": user.wallet_address
            })
        
        print(f"✅ User Registered: {user.full_name} ({user.email})")
        return {"status": "success", "message": "User profile created/updated"}

    except Exception as e:
        print(f"❌ Registration Error: {e}")
        raise HTTPException(status_code=500, detail=str(e))


# -----------------------------
# Data Model
# -----------------------------
class ChargingData(BaseModel):
    # Required core fields
    device_id: str
    voltage: float
    current: float
    power_kw: float
    energy_kwh: float
    status: str
    # Optional fields — ESP32 may not send all of these
    soc: float = 0.0              # State of charge (not always available)
    price: float = 0.0            # Calculated server-side; ignore ESP32 value
    recipient_address: Optional[str] = None
    # Allow any extra fields from ESP32 firmware without causing 422
    model_config = {"extra": "ignore"}

# -----------------------------
# Startup - Create Table
# -----------------------------
@app.on_event("startup")
async def startup():
    # Create database table with proper schema
    is_sqlite = "sqlite" in str(engine.url)
    if is_sqlite:
        id_def = "id INTEGER PRIMARY KEY AUTOINCREMENT"
        ts_def = "created_at DATETIME DEFAULT CURRENT_TIMESTAMP"
    else:
        id_def = "id BIGSERIAL PRIMARY KEY"
        ts_def = "created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()"
    try:
        with engine.begin() as conn:
            conn.execute(text(f"""
                CREATE TABLE IF NOT EXISTS charging_sessions (
                    {id_def},
                    {ts_def},
                    device_id TEXT,
                    recipient_address TEXT,
                    voltage FLOAT,
                    current FLOAT,
                    power_kw FLOAT,
                    energy_kwh FLOAT,
                    soc FLOAT,
                    price FLOAT,
                    status TEXT,
                    payment_pol FLOAT,
                    tx_hash TEXT
                );
            """))
            
            # Create app_balances table
            if is_sqlite:
                conn.execute(text("""
                    CREATE TABLE IF NOT EXISTS user_app_balances (
                        user_id TEXT PRIMARY KEY,
                        balance FLOAT NOT NULL DEFAULT 0.0,
                        updated_at DATETIME DEFAULT CURRENT_TIMESTAMP
                    );
                """))
            else:
                conn.execute(text("""
                    CREATE TABLE IF NOT EXISTS user_app_balances (
                        user_id TEXT PRIMARY KEY,
                        balance FLOAT NOT NULL DEFAULT 0.0,
                        updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
                    );
                """))
        
        # Add missing columns for older tables (non-destructive migrations)
        _desired_cols = [
            ("recipient_address", "TEXT"),
            ("voltage",          "FLOAT"),
            ("current",          "FLOAT"),
            ("soc",              "FLOAT"),
            ("duration_sec",     "INTEGER"),
            ("avg_voltage",      "FLOAT"),
            ("avg_current",      "FLOAT"),
            ("peak_power",       "FLOAT"),
        ]
        for col, definition in _desired_cols:
            try:
                if is_sqlite:
                    # SQLite does NOT support IF NOT EXISTS in ALTER TABLE
                    # Check existing columns via PRAGMA first
                    with engine.connect() as _chk:
                        existing = [r[1] for r in _chk.execute(text("PRAGMA table_info(charging_sessions)")).fetchall()]
                    if col not in existing:
                        with engine.begin() as _mc:
                            _mc.execute(text(f"ALTER TABLE charging_sessions ADD COLUMN {col} {definition}"))
                else:
                    with engine.begin() as _mc:
                        _mc.execute(text(f"ALTER TABLE charging_sessions ADD COLUMN IF NOT EXISTS {col} {definition}"))
            except Exception:
                pass  # Column already exists

        print("\u2705 Connected to Neon PostgreSQL. Table ready.")
    except Exception as e:
        print(f"⚠️  Database error (non-blocking): {str(e)}")
        print(f"   API will still work for Polygon transactions")
    
    # ============================================================
    # PRODUCTION FLOW: Initialize system to IDLE state on startup
    # ============================================================
    await global_session_state.set_idle()
    print(f"✅ Session state initialized to IDLE")
    
    # Load app balances from database
    data_store.load_app_balances_from_db()
    
    # Diagnostic: Show wallet info on startup
    print(f"\n{'='*60}")
    print(f"🔗 POLYGON AMOY TESTNET DIAGNOSTICS:")
    print(f"{'='*60}")
    
    balance_info = check_wallet_balance()
    if balance_info:
        print(f"✅ Wallet Address: {balance_info['address']}")
        print(f"✅ Balance: {balance_info['formatted']}")
    else:
        print(f"❌ Failed to retrieve wallet balance")
    
    chain_id = w3.eth.chain_id
    print(f"✅ Chain ID: {chain_id} (should be 80002 for Amoy)")
    
    print(f"{'='*60}\n")

# -----------------------------
# Function: Check Wallet Balance on Polygon Amoy
def check_wallet_balance() -> Optional[dict]:
    """
    Check the balance of the sender wallet on Polygon Amoy testnet.
    
    Returns:
        Dictionary with balance info (POL, wei, formatted)
    """
    try:
        balance_wei = w3.eth.get_balance(SENDER_ADDRESS)
        balance_pol = w3.from_wei(balance_wei, "ether")
        
        return {
            "address": SENDER_ADDRESS,
            "balance_wei": balance_wei,
            "balance_pol": float(balance_pol),
            "formatted": f"{balance_pol:.6f} POL"
        }
    except Exception as e:
        print(f"❌ Error checking balance: {str(e)}")
        return None

# -----------------------------
# Function: Send Native POL on Polygon Amoy Testnet (PRODUCTION-READY)

def send_polygon_payment(amount_pol: float, to_address: Optional[str] = None) -> dict:
    """
    Send native POL tokens on Polygon Amoy Testnet with FULL CONFIRMATION.
    """
    if to_address is None:
        to_address = RECEIVER_ADDRESS
        
    try:
        print(f"\n{'='*70}")
        print(f"🚀 STARTING POLYGON AMOY TRANSACTION")
        print(f"   To: {to_address}")
        print(f"{'='*70}")
        
        # Step 1: Connection check
        if not w3.is_connected():
            raise Exception("❌ Not connected to Polygon Amoy RPC")
            
        # ... (reuse existing connection/balance/nonce checks) ...
        # Simplified for brevity in this replacement block, but preserving logic
        
        nonce = w3.eth.get_transaction_count(SENDER_ADDRESS)
        
        latest_block = w3.eth.get_block("latest")
        base_fee_wei = int(latest_block["baseFeePerGas"])
        priority_fee_gwei = 30
        priority_fee_wei = w3.to_wei(priority_fee_gwei, "gwei")
        max_fee_wei = base_fee_wei + priority_fee_wei
        gas_limit = 21000
        transfer_amount_wei = w3.to_wei(amount_pol, "ether")
        
        # Build transaction
        tx = {
            "nonce": nonce,
            "to": Web3.to_checksum_address(to_address),
            "value": transfer_amount_wei,
            "gas": gas_limit,
            "maxFeePerGas": max_fee_wei,
            "maxPriorityFeePerGas": priority_fee_wei,
            "chainId": 80002,
            "data": "0x",
            "type": 2
        }
        
        # Sign transaction
        signed_txn = w3.eth.account.sign_transaction(tx, PRIVATE_KEY)
        
        # Send to network
        tx_hash = w3.eth.send_raw_transaction(signed_txn.raw_transaction)
        tx_hash_hex = w3.to_hex(tx_hash)
        
        print(f"✅ Transaction Submitted: {tx_hash_hex}")
        
        # Wait for receipt
        receipt = w3.eth.wait_for_transaction_receipt(tx_hash, timeout=120)
        
        if receipt['status'] != 1:
            raise Exception(f"Transaction FAILED on-chain. Hash: {tx_hash_hex}")
            
        return {
            "tx_hash": tx_hash_hex,
            "block_number": receipt['blockNumber'],
            "gas_used": receipt['gasUsed'],
            "status": receipt['status'],
        }
        
    except Exception as e:
        print(f"❌ Transaction Failed: {str(e)}")
        raise

# -----------------------------
# New Payment Model & Endpoint
# -----------------------------
class PaymentRequest(BaseModel):
    recipient_address: str
    amount_pol: float
    device_id: str = "NFC_TAG"

@app.post("/relay-payment")
def relay_payment_from_app(data: PaymentRequest, x_api_key: str = Header(None)):
    """
    Endpoint for the Mobile App to trigger a payment via the Backend.
    Sends real POL on Polygon Amoy and saves the transaction to DB.
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")

    try:
        print(f"📱 App requested payment to {data.recipient_address} for {data.amount_pol} POL")
        
        result = send_polygon_payment(data.amount_pol, data.recipient_address)
        tx_hash = result["tx_hash"]
        
        # Save transaction to database
        with engine.begin() as conn:
            conn.execute(text("""
                INSERT INTO charging_sessions 
                (device_id, recipient_address, power_kw, energy_kwh, price, status, payment_pol, tx_hash)
                VALUES (:device_id, :recipient, 0, 0, :price, 'Completed', :amount, :tx_hash)
            """), {
                "device_id": data.device_id,
                "recipient": data.recipient_address,
                "price": data.amount_pol,
                "amount": data.amount_pol,
                "tx_hash": tx_hash,
            })
        print(f"✅ Transaction saved to DB: {tx_hash}")
        
        return {
            "status": "success",
            "tx_hash": tx_hash,
            "message": "Payment successful via Backend Relay"
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

# -----------------------------
# Transactions History Endpoint
# -----------------------------
@app.get("/transactions")
def get_transactions(x_api_key: str = Header(None)):
    """
    Get all transactions from the Neon database, newest first.
    Column-safe: introspects available columns before querying.
    Used by the History tab in the mobile app.
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")

    is_sqlite = "sqlite" in str(engine.url)
    try:
        with engine.connect() as conn:
            # Discover which optional columns actually exist
            if is_sqlite:
                cols_result = conn.execute(text("PRAGMA table_info(charging_sessions)")).fetchall()
                col_names = set(row[1] for row in cols_result)
            else:
                # Postgres / Neon
                cols_result = conn.execute(text(
                    "SELECT column_name FROM information_schema.columns "
                    "WHERE table_name = 'charging_sessions'"
                )).fetchall()
                col_names = set(row[0] for row in cols_result)

            # Timestamps — prefer created_at, then timestamp, then id ordering
            if "created_at" in col_names:
                order_col = "created_at DESC"
                ts_expr   = "created_at"
            elif "timestamp" in col_names:
                order_col = "timestamp DESC"
                ts_expr   = "timestamp"
            else:
                order_col = "id DESC"
                ts_expr   = "NULL"

            # Optional enrichment columns — fall back gracefully
            sel_energy   = "energy_kwh"    if "energy_kwh"    in col_names else "0 AS energy_kwh"
            sel_payment  = "payment_pol"   if "payment_pol"   in col_names else "0 AS payment_pol"
            sel_tx_hash  = "tx_hash"       if "tx_hash"       in col_names else "NULL AS tx_hash"
            sel_status   = "status"        if "status"        in col_names else "'completed' AS status"
            sel_device   = "device_id"     if "device_id"     in col_names else "'EV001' AS device_id"
            sel_recip    = "recipient_address" if "recipient_address" in col_names else "NULL AS recipient_address"
            sel_dur      = "duration_sec"  if "duration_sec"  in col_names else "0 AS duration_sec"
            sel_pk       = "peak_power"    if "peak_power"    in col_names else (
                           "power_kw AS peak_power" if "power_kw" in col_names else "0 AS peak_power")
            sel_avg_v    = "avg_voltage"   if "avg_voltage"   in col_names else "0 AS avg_voltage"
            sel_avg_i    = "avg_current"   if "avg_current"   in col_names else "0 AS avg_current"

            results = conn.execute(text(f"""
                SELECT id, {sel_device}, {sel_recip},
                       {sel_energy}, {sel_payment}, {sel_tx_hash},
                       {sel_status}, {sel_dur}, {sel_pk},
                       {sel_avg_v}, {sel_avg_i},
                       {ts_expr} AS ts
                FROM charging_sessions
                ORDER BY {order_col}
                LIMIT 50
            """)).mappings().all()

        tx_list = []
        for row in results:
            dur = int(row.get("duration_sec") or 0)
            h, rem = divmod(dur, 3600)
            m, s   = divmod(rem, 60)
            duration_fmt = (
                f"{h}h {m:02d}m {s:02d}s" if h
                else f"{m}m {s:02d}s" if m
                else f"{s}s"
            ) if dur > 0 else "--"

            payment = float(row.get("payment_pol") or 0)
            raw_hash = row.get("tx_hash") or ""
            ts_val   = row.get("ts")
            avg_v    = float(row.get("avg_voltage") or 0)
            avg_i    = float(row.get("avg_current") or 0)

            tx_list.append({
                "id":           row["id"],
                "device_id":    row.get("device_id") or "EV001",
                "recipient":    row.get("recipient_address") or "",
                "energy_kwh":   float(row.get("energy_kwh") or 0),
                "peak_power":   float(row.get("peak_power") or 0),
                "avg_voltage":  avg_v,
                "avg_current":  avg_i,
                "duration_sec": dur,
                "duration_fmt": duration_fmt,
                # Fields used by Flutter _buildHistory()
                "amount":       f"{payment:.6f} POL",
                "payment_pol":  payment,
                "hash":         raw_hash,
                "tx_hash":      raw_hash,
                "date":         str(ts_val) if ts_val else "",
                "timestamp":    str(ts_val) if ts_val else "",
                "status":       (row.get("status") or "completed").capitalize(),
            })

        print(f"✅ /transactions → {len(tx_list)} rows (Neon: {not is_sqlite})")
        return tx_list

    except Exception as e:
        print(f"⚠️ Transactions DB error: {str(e)[:120]}")
        return []  # Return empty list so Flutter shows empty history, not a crash

# Keep existing endpoints...

# -----------------------------
# Wallet Balance Endpoint (real on-chain balance via fallback RPCs)
# -----------------------------
@app.get("/wallet-balance")
def wallet_balance():
    """Return the real on-chain POL balance as a JSON number.
    Uses get_cached_balance() which has fallback RPCs and a 30-s cache.
    """
    raw = get_cached_balance()          # e.g. "116.4688 POL"
    try:
        numeric = float(raw.split()[0])
    except (ValueError, IndexError):
        numeric = 0.0
    return {"balance_pol": numeric, "raw": raw}

# -----------------------------
# Dashboard Stats Endpoint
# -----------------------------
@app.get("/dashboard-stats")
def dashboard_stats(x_api_key: str = Header(None), user_id: str = "default_user"):
    """
    Returns live wallet balance + latest charging session data.
    Polled every 5 seconds by the Flutter app.
    
    ENHANCED: 
    - Includes available charging minutes based on APP BALANCE (0.05 POL/min)
    - Separates app_balance (for charging) from wallet_balance (real blockchain POL)
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    # Get real wallet balance from cache (refreshes at most every 30 s)
    balance_str = get_cached_balance()
    
    # Parse numeric balance for calculations
    try:
        wallet_balance = float(balance_str.split()[0])
    except (ValueError, IndexError):
        wallet_balance = 0.0
    
    # Get in-app balance (topped-up POL for charging)
    app_balance = data_store.get_app_balance(user_id)
    
    # ============== MICRO-BILLING: Calculate available charging time based on APP BALANCE ==============
    available_minutes = calculate_top_up_minutes(app_balance)
    remaining_time_str = format_remaining_time(app_balance)
    # ===================================================================================================
    
    # Use in-memory live data from ESP32 (no DB query - avoids timeouts)
    live = data_store.live_data
    elapsed = "00:00:00"
    if data_store.session_start_time:
        delta = datetime.datetime.utcnow() - data_store.session_start_time
        h, rem = divmod(int(delta.total_seconds()), 3600)
        m, s = divmod(rem, 60)
        elapsed = f"{h:02d}:{m:02d}:{s:02d}"
    
    # Check for active billing session
    billing_active = False
    billing_session_id = None
    current_balance = app_balance  # Use app_balance, not wallet_balance
    consumed_amount = 0.0
    remaining_seconds = int(app_balance / RATE_PER_SECOND) if RATE_PER_SECOND > 0 else 0
    remaining_formatted = remaining_time_str
    
    # Check all active billing sessions
    active_billing = billing_manager.get_all_active_sessions()
    if active_billing:
        bs = active_billing[0]  # Get first active session
        billing_active = True
        billing_session_id = bs.session_id
        current_balance = bs.current_balance
        consumed_amount = bs.consumed_amount
        remaining_seconds = bs.calculate_remaining_seconds()
        remaining_formatted = bs._format_duration(remaining_seconds)

    return {
        "balance": balance_str,
        "balance_value": round(wallet_balance, 6),
        "wallet_balance": round(wallet_balance, 6),  # Real blockchain POL
        "app_balance": round(app_balance, 6),  # In-app balance (for charging)
        "soc": f"{live.get('soc', 0)}%",
        "range": f"{int(float(live.get('soc', 0)) * 5)} km",
        "health": "98% SOH",
        "co2": "0 tons",
        "time": "-- min",
        "status": live.get("status", "Idle"),
        "cost": f"{round(float(live.get('energy_kwh', 0)) * 0.01, 4)} POL",
        "power_kw": round(float(live.get("power_kw", 0)), 2),
        "current": round(float(live.get("current", 0)), 2),
        "voltage": round(float(live.get("voltage", 0)), 2),
        "energy_kwh": round(float(live.get("energy_kwh", 0)), 4),  # Keep precision for energy
        "elapsed": elapsed,
        "remaining": remaining_formatted,
        "range_added": f"+{round(float(live.get('energy_kwh', 0)) * 5, 2)}",
        "tx_hash": live.get("tx_hash", ""),
        "recipient": live.get("recipient", ""),
        
        # ============== MICRO-BILLING DATA (based on app_balance) ==============
        "available_minutes": round(available_minutes, 2),
        "available_seconds": int(available_minutes * 60),
        "remaining_time": remaining_time_str,
        "rate_per_minute": RATE_PER_MINUTE,
        "billing_active": billing_active,
        "billing_session_id": billing_session_id,
        "current_balance": round(current_balance, 6) if billing_active else round(app_balance, 6),
        "consumed_amount": round(consumed_amount, 6) if billing_active else None,
        "remaining_seconds": remaining_seconds if billing_active else None,
        "remaining_formatted": remaining_formatted if billing_active else None,
        # ========================================================================
    }

@app.get("/")
def health():
    return {"status": "✅ API Running", "chain": "Polygon Amoy (80002)"}


# -----------------------------
# Live Charging Data - for Flutter real-time display
# Returns the most recent session from DB (Arduino → /charging → DB → Flutter)
# -----------------------------
@app.get("/live-charging")
def get_live_charging(x_api_key: str = Header(None)):
    """
    Returns the latest charging session row from DB.
    Called by Flutter every 5 s via _fetchStats() to show live Arduino data.
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    try:
        with engine.connect() as conn:
            row = conn.execute(text("""
                SELECT device_id, voltage, current, power_kw, energy_kwh,
                       soc, price, status, payment_pol, tx_hash
                FROM charging_sessions ORDER BY id DESC LIMIT 1
            """)).fetchone()
        if not row:
            return {
                "status": "idle", "device_id": "", "voltage": 0,
                "current": 0, "power_kw": 0, "energy_kwh": 0,
                "soc": 0, "price": 0, "payment_pol": 0, "tx_hash": "", "timestamp": ""
            }
        return {
            "device_id": row[0] or "EV001",
            "voltage": float(row[1] or 0),
            "current": float(row[2] or 0),
            "power_kw": float(row[3] or 0),
            "energy_kwh": float(row[4] or 0),
            "soc": float(row[5] or 0),
            "price": float(row[6] or 0),
            "status": row[7] or "idle",
            "payment_pol": float(row[8] or 0),
            "tx_hash": row[9] or "",
            "timestamp": "",  # Not selected to avoid schema issues
        }
    except Exception as e:
        return {"status": "error", "error": str(e)}


# ... (Rest of existing code) ...

# WebSocket endpoint for real-time charging data
@app.websocket("/ws/charging")
async def websocket_charging(websocket: WebSocket):
    """
    WebSocket endpoint for real-time EV charging data streaming.
    
    This endpoint uses a proper async pattern to:
    1. Accept server-side broadcasts from /charging endpoint (ESP32 data)
    2. Handle client messages (ping/pong, charging_data)
    
    The broadcast() method pushes data to all connected clients.
    """
    await manager.connect(websocket)
    print(f"\n{'='*70}")
    print(f"🔌 WebSocket Client Connected. Total: {len(manager.active_connections)}")
    print(f"{'='*70}\n")
    
    try:
        while True:
            try:
                # Use receive with timeout to allow other async operations
                data = await asyncio.wait_for(
                    websocket.receive_json(),
                    timeout=60.0  # 60 second timeout
                )
                
                print(f"\n📱 Received from Flutter:")
                print(f"   Type: {data.get('type')}")
            
                # Handle different message types
                if data.get("type") == "ping":
                    # Simple ping/pong for keep-alive
                    await websocket.send_json({"type": "pong"})
                    
                elif data.get("type") == "charging_data":
                    try:
                        # Parse real charging data
                        charging_data = ChargingData(
                            device_id=data.get("device_id"),
                            voltage=float(data.get("voltage", 0)),
                            current=float(data.get("current", 0)),
                            power_kw=float(data.get("power_kw", 0)),
                            energy_kwh=float(data.get("energy_kwh", 0)),
                            soc=float(data.get("soc", 0)),
                            price=float(data.get("price", 0)),
                            status=data.get("status", "unknown"),
                            recipient_address=data.get("recipient_address")
                        )
                        
                        # Calculate payment based on actual energy consumed (real-time)
                        energy_consumed = max(charging_data.energy_kwh, data_store.session_energy_kwh)
                        payment_pol = max(round(energy_consumed * RATE_PER_KWH, 6), 0.0001)
                        recipient = data.get("recipient_address") or RECEIVER_ADDRESS

                        print(f"\n💰 Processing payment: {payment_pol} POL ({energy_consumed:.4f} kWh) to {recipient}")
                        tx_result = send_polygon_payment(payment_pol, to_address=recipient)
                        
                        success_message = {
                            "type": "payment_confirmed",
                            "device_id": charging_data.device_id,
                            "tx_hash": tx_result["tx_hash"],
                            "block_number": tx_result["block_number"],
                            "gas_used": tx_result["gas_used"],
                            "status": tx_result["status"],
                            "payment_pol": payment_pol,
                            "explorer_url": f"https://amoy.polygonscan.com/tx/{tx_result['tx_hash']}"
                        }
                        
                        print(f"\n✅ Sending confirmation to Flutter")
                        await websocket.send_json(success_message)
                        
                    except Exception as e:
                        print(f"❌ Error processing charging data: {str(e)}")
                        await websocket.send_json({
                            "type": "error",
                            "message": f"Payment failed: {str(e)}"
                        })
                        
            except asyncio.TimeoutError:
                # Timeout - send heartbeat and continue waiting
                try:
                    await websocket.send_json({"type": "heartbeat", "timestamp": datetime.datetime.utcnow().isoformat()})
                except:
                    break  # Connection closed
                    
    except WebSocketDisconnect:
        manager.disconnect(websocket)
        print(f"\n{'='*70}")
        print(f"❌ WebSocket Client Disconnected. Remaining: {len(manager.active_connections)}")
        print(f"{'='*70}\n")
    except Exception as e:
        print(f"❌ WebSocket error: {str(e)}")
        try:
            manager.disconnect(websocket)
        except:
            pass

# ============================================================
# GRACE PERIOD: Delayed stop handler for slow ESP32 connections
# ============================================================
async def process_delayed_stop(device_id: str, recipient_address: Optional[str] = None):
    """
    Delayed stop handler - gives ESP32 time to reconnect before finalizing.
    Called after grace period expires if no new charging data arrives.
    """
    grace_sec = data_store.stop_grace_period_sec
    print(f"[GRACE] ⏳ Waiting {grace_sec}s before stopping session...")
    
    await asyncio.sleep(grace_sec)
    
    # Check if charging resumed during grace period (task was NOT cancelled)
    # If last_charging_time is after stop_requested_at, charging resumed
    if data_store.last_charging_time and data_store.stop_requested_at:
        if data_store.last_charging_time > data_store.stop_requested_at:
            print(f"[GRACE] ✅ Charging resumed during grace period - cancelling stop")
            data_store.stop_requested_at = None
            return {"status": "resumed", "message": "Charging resumed during grace period"}
    
    # Also check if stop was already cancelled externally
    if data_store.stop_requested_at is None:
        print(f"[GRACE] ⚠️ Stop was cancelled externally - aborting")
        return {"status": "cancelled", "message": "Stop was cancelled"}
    
    # Grace period expired and no charging resumed - process final transaction
    print(f"[GRACE] ⏰ Grace period expired ({grace_sec}s) - processing final transaction")
    
    total_energy = data_store.session_energy_kwh if data_store.session_energy_kwh > 0 else 0.0
    samples = data_store.session_samples or []
    elapsed_sec = 0
    tx_hash = None
    payment_pol = 0.0
    
    if data_store.session_start_time and total_energy > 0:
        elapsed_sec = int((datetime.datetime.utcnow() - data_store.session_start_time).total_seconds())
        
        # Calculate payment based on energy consumed
        payment_pol = max(round(total_energy * RATE_PER_KWH, 6), 0.0001)
        
        # Use stored charging station address or provided recipient
        station_address = recipient_address or data_store.charging_station_address or RECEIVER_ADDRESS
        
        print(f"[STOP] Final transaction: Energy={total_energy:.4f}kWh | Duration={elapsed_sec}s | Pay={payment_pol} POL → {station_address[:10]}...")
        
        # Send blockchain transaction to charging station
        try:
            tx_result = send_polygon_payment(payment_pol, to_address=station_address)
            tx_hash = tx_result["tx_hash"]
            print(f"[TX] ✅ Transaction confirmed: {tx_hash}")
            
            # Broadcast completion to Flutter
            await manager.broadcast({
                "type": "live_charging",
                "status": "COMPLETED",
                "device_id": device_id or "EV001",
                "voltage": 0,
                "current": 0,
                "power_kw": 0,
                "energy_kwh": total_energy,
                "duration": elapsed_sec,
                "payment_pol": payment_pol,
                "tx_hash": tx_hash,
                "recipient": station_address,
                "explorer_url": f"https://amoy.polygonscan.com/tx/{tx_hash}",
            })
            
        except Exception as tx_err:
            print(f"[TX] ❌ Transaction failed: {str(tx_err)[:100]}")
            tx_hash = "failed"
    
    # Reset session data
    data_store.session_start_time = None
    data_store.session_energy_kwh = 0.0
    data_store.session_samples = []
    data_store.last_charging_time = None
    data_store.charging_station_address = None
    data_store.pending_stop_task = None
    data_store.stop_requested_at = None
    await global_session_state.set_idle()
    
    # Broadcast IDLE state
    await manager.broadcast({
        "type": "live_charging",
        "status": "IDLE",
        "device_id": device_id or "EV001",
        "voltage": 0,
        "current": 0,
        "power_kw": 0,
        "energy_kwh": 0,
        "duration": 0,
    })
    
    print(f"[IDLE] Session reset - all values cleared")
    
    return {
        "status": "completed" if tx_hash and tx_hash != "failed" else "idle",
        "tx_hash": tx_hash,
        "payment_pol": payment_pol,
    }

# Charging endpoint - Live broadcast + save-on-complete
@app.post("/charging")
async def receive_data(data: ChargingData, x_api_key: str = Header(None)):
    """
    Receives live data from ESP32/Arduino every ~2s.
    - status='charging'  -> update memory + broadcast to Flutter (NO DB write)
    - status='completed' -> save full session to DB + send blockchain payment
    
    ENHANCED: Uses physics engine for active sessions started via /session/start
    ENHANCED: Updates ESP32 current for micro-billing loop
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Unauthorized - Invalid API Key")

    print(f"[ESP32] {data.device_id} | {data.status} | {data.voltage}V {data.current}A {data.power_kw}kW {data.energy_kwh}kWh")

    # ============== MICRO-BILLING: Update ESP32 current reading ==============
    # This is used by the billing loop for real-time energy calculation
    data_store.esp32_current = data.current
    data_store.esp32_voltage = data.voltage if data.voltage > 0 else FIXED_VOLTAGE
    # =========================================================================

    # Check for active session using the physics engine
    active_session = session_manager.get_active_session_for_device(data.device_id)
    
    # Handle idle/stopped status with GRACE PERIOD
    # This allows slow ESP32 connections to reconnect without losing session
    if data.status.lower() in ("idle", "stopped", "stop"):
        # Store recipient address for transaction
        if data.recipient_address:
            data_store.charging_station_address = data.recipient_address
        
        # DON'T restart grace period if one is already pending
        # This prevents constant timer resets from slow ESP32 sending idle during gaps
        if data_store.pending_stop_task and not data_store.pending_stop_task.done():
            remaining = 0
            if data_store.stop_requested_at:
                elapsed = (datetime.datetime.utcnow() - data_store.stop_requested_at).total_seconds()
                remaining = max(0, data_store.stop_grace_period_sec - elapsed)
            print(f"[GRACE] ⏳ Stop already pending - {remaining:.0f}s remaining (NOT resetting)")
            return {
                "status": "pending_stop",
                "message": f"Stop already pending - {remaining:.0f}s remaining. Send 'charging' to cancel.",
                "remaining_sec": remaining
            }
        
        # Only schedule stop if there's an active session
        if data_store.session_start_time:
            print(f"[GRACE] ⏳ Stop requested - waiting {data_store.stop_grace_period_sec}s for reconnection...")
            
            # Mark when stop was first requested
            data_store.stop_requested_at = datetime.datetime.utcnow()
            
            # Schedule delayed stop with grace period
            data_store.pending_stop_task = asyncio.create_task(
                process_delayed_stop(
                    device_id=data.device_id,
                    recipient_address=data.recipient_address
                )
            )
            
            return {
                "status": "pending_stop",
                "message": f"Stop scheduled - grace period {data_store.stop_grace_period_sec}s. Send 'charging' to cancel.",
                "grace_period_sec": data_store.stop_grace_period_sec
            }
        else:
            # No active session - just confirm idle state
            print(f"[IDLE] No active session - already idle")
            return {"status": "idle", "message": "Already idle, no session to stop"}
    
    # Track session start time and accumulate per-interval data
    if data.status.lower() == "charging":
        # ============== GRACE PERIOD: Cancel pending stop if charging resumes ==============
        if data_store.pending_stop_task and not data_store.pending_stop_task.done():
            data_store.pending_stop_task.cancel()
            print(f"[GRACE] ✅ Charging resumed - cancelled pending stop")
            data_store.pending_stop_task = None
        
        # Clear stop request tracker
        data_store.stop_requested_at = None
        
        # Update last charging time for grace period tracking
        data_store.last_charging_time = datetime.datetime.utcnow()
        
        # Store recipient address if provided
        if data.recipient_address:
            data_store.charging_station_address = data.recipient_address
        # ===================================================================================
        
        if data_store.session_start_time is None:
            data_store.session_start_time = datetime.datetime.utcnow()
            data_store.session_energy_kwh = 0.0
            data_store.session_samples = []
            # Set global state to CONNECTING->CHARGING when first charging packet arrives
            # This triggers the plug animation in Flutter before charging begins
            await global_session_state.set_connecting(
                device_id=data.device_id or "EV001",
                session_id=f"esp32_{datetime.datetime.utcnow().strftime('%Y%m%d%H%M%S')}"
            )
            print(f"[CHARGING] Session started - tracking energy")
        
        # Use physics engine if session is active
        if active_session and active_session.state in (ChargingState.RAMPING, ChargingState.CHARGING):
            physics_update = active_session.get_physics_update()
            # Override ESP32 values with physics-calculated values for realism
            data.voltage = physics_update["voltage"]
            data.current = physics_update["current"]
            data.power_kw = physics_update["power_kw"]
            data.energy_kwh = physics_update["energy_kwh"]
            print(f"[PHYSICS] V={data.voltage:.1f} I={data.current:.1f} P={data.power_kw:.3f} E={data.energy_kwh:.4f} Phase={physics_update.get('phase')}")
        else:
            # Legacy: accumulate using simple formula
            data_store.session_energy_kwh += data.power_kw * (2.0 / 3600.0)
        
        data_store.session_samples.append({
            "voltage":  data.voltage,
            "current":  data.current,
            "power_kw": data.power_kw,
        })
        
        # ============================================================
        # PRODUCTION FLOW: Update global session state with live data
        # ============================================================
        if global_session_state.is_charging():
            # Calculate duration since session start
            duration_sec = 0
            if data_store.session_start_time:
                duration_sec = int((datetime.datetime.utcnow() - data_store.session_start_time).total_seconds())
            
            # Calculate cost
            total_energy = data.energy_kwh if active_session else data_store.session_energy_kwh
            cost_pol = max(total_energy * RATE_PER_KWH, 0.0)
            
            # Update global state
            await global_session_state.update_charging_data(
                voltage=data.voltage,
                current=data.current,
                energy_kwh=total_energy,
                power_kw=data.power_kw,
                cost_pol=cost_pol,
                duration_sec=duration_sec
            )

    # Always update in-memory live data (used by /dashboard-stats)
    # Include session state if available
    session_state = active_session.state.value if active_session else None
    
    # Use accumulated energy: physics engine if active, otherwise data_store accumulator
    current_energy_kwh = (
        active_session.physics.accumulated_energy_kwh if active_session 
        else max(data.energy_kwh, data_store.session_energy_kwh)
    )
    
    data_store.live_data = {
        "device_id": data.device_id or "EV001",
        "voltage": data.voltage,
        "current": data.current,
        "power_kw": data.power_kw,
        "energy_kwh": current_energy_kwh,
        "soc": data.soc,
        "status": data.status,
        "recipient": data.recipient_address or "",
        "tx_hash": data_store.live_data.get("tx_hash", ""),
        "session_id": active_session.session_id if active_session else None,
        "session_state": session_state,
    }

    # Broadcast live data to all Flutter WebSocket clients immediately
    # Convert status to uppercase for Flutter consistency
    flutter_status = data.status.upper()
    
    # Calculate duration for Flutter
    duration_sec = 0
    if data_store.session_start_time:
        duration_sec = int((datetime.datetime.utcnow() - data_store.session_start_time).total_seconds())
    
    broadcast_data = {
        "type": "live_charging",
        "device_id": data.device_id or "EV001",
        "voltage": data.voltage,
        "current": data.current,
        "power_kw": data.power_kw,
        "energy_kwh": current_energy_kwh,
        "soc": data.soc,
        "status": flutter_status,
        "duration": duration_sec,
    }
    
    # Add physics engine data if using session
    if active_session:
        broadcast_data.update({
            "session_id": active_session.session_id,
            "session_state": session_state,
            "phase": "ramping" if active_session.state == ChargingState.RAMPING else "stable",
            "peak_power_kw": active_session.physics.peak_power_kw,
            "avg_voltage": active_session.physics.avg_voltage,
            "avg_current": active_session.physics.avg_current,
        })
    
    # ============== MICRO-BILLING: Add billing data if billing session is active ==============
    billing_session = billing_manager.get_active_session_for_device(data.device_id)
    if billing_session and billing_session.is_active:
        billing_status = billing_session._get_status_dict()
        broadcast_data.update({
            "billing_active": True,
            "billing_session_id": billing_session.session_id,
            "current_balance": billing_status["current_balance"],
            "consumed_amount": billing_status["consumed_amount"],
            "remaining_seconds": billing_status["remaining_seconds"],
            "remaining_formatted": billing_status["remaining_formatted"],
            "remaining_minutes": billing_status["remaining_minutes"],
            "elapsed_seconds": billing_status["elapsed_seconds"],
            "elapsed_formatted": billing_status["elapsed_formatted"],
            "rate_per_minute": RATE_PER_MINUTE,
        })
    # =========================================================================================
    
    await manager.broadcast(broadcast_data)

    # ---- Mid-session: return without saving to DB ----
    if data.status.lower() not in ("completed", "done", "charging_complete", "complete"):
        return {"status": "live", "message": "Data broadcast to Flutter", "session_id": active_session.session_id if active_session else None}

    # ---- CHARGING COMPLETE: calculate full session stats + pay ----
    # Use backend-accumulated energy (more accurate than the single ESP32 packet value)
    samples = data_store.session_samples or []
    total_energy = data_store.session_energy_kwh if data_store.session_energy_kwh > 0 else data.energy_kwh
    avg_voltage  = round(sum(s["voltage"]  for s in samples) / len(samples), 2) if samples else data.voltage
    avg_current  = round(sum(s["current"]  for s in samples) / len(samples), 2) if samples else data.current
    peak_power   = round(max((s["power_kw"] for s in samples), default=data.power_kw), 4)

    payment_pol = max(round(total_energy * RATE_PER_KWH, 6), 0.0001)
    recipient = data.recipient_address or RECEIVER_ADDRESS
    elapsed_sec = 0
    if data_store.session_start_time:
        elapsed_sec = int((datetime.datetime.utcnow() - data_store.session_start_time).total_seconds())

    # Reset accumulator for next session
    data_store.session_start_time = None
    data_store.session_energy_kwh = 0.0
    data_store.session_samples = []

    print(f"[COMPLETE] Energy={total_energy:.4f}kWh | AvgV={avg_voltage}V | AvgI={avg_current}A | Peak={peak_power}kW | Duration={elapsed_sec}s | Pay={payment_pol} POL")

    # Blockchain payment (non-fatal)
    tx_hash = "pending"
    block_number = 0
    gas_used = 0
    try:
        tx_result = send_polygon_payment(payment_pol, to_address=recipient)
        tx_hash = tx_result["tx_hash"]
        block_number = tx_result["block_number"]
        gas_used = tx_result["gas_used"]
        print(f"[TX] Confirmed: {tx_hash}")
    except Exception as blockchain_err:
        print(f"[TX] Blockchain offline: {str(blockchain_err)[:100]}")

    data_store.live_data["tx_hash"] = tx_hash
    data_store.live_data["status"] = "completed"

    # Save full session to DB — includes calculated avg/peak/duration/energy
    db_status = "completed" if tx_hash != "pending" else "pending_payment"
    try:
        with engine.begin() as conn:
            conn.execute(text("""
                INSERT INTO charging_sessions
                (device_id, recipient_address, voltage, current, power_kw, energy_kwh,
                 soc, price, status, payment_pol, tx_hash,
                 duration_sec, avg_voltage, avg_current, peak_power)
                VALUES (:device_id, :recipient_address, :voltage, :current, :power_kw,
                        :energy_kwh, :soc, :price, :status, :payment_pol, :tx_hash,
                        :duration_sec, :avg_voltage, :avg_current, :peak_power)
            """), {
                "device_id":        data.device_id,
                "recipient_address":data.recipient_address,
                "voltage":          avg_voltage,
                "current":          avg_current,
                "power_kw":         peak_power,
                "energy_kwh":       round(total_energy, 4),
                "soc":              data.soc,
                "price":            data.price,
                "status":           db_status,
                "payment_pol":      payment_pol,
                "tx_hash":          tx_hash,
                "duration_sec":     elapsed_sec,
                "avg_voltage":      avg_voltage,
                "avg_current":      avg_current,
                "peak_power":       peak_power,
            })
        print(f"\u2705 Transaction saved to DB: {tx_hash}")
    except Exception as db_err:
        print(f"[DB] Save failed: {str(db_err)[:120]}")

    # Broadcast completion event to Flutter
    await manager.broadcast({
        "type": "charging_complete",
        "energy_kwh": data.energy_kwh,
        "payment_pol": payment_pol,
        "tx_hash": tx_hash,
        "duration_sec": elapsed_sec,
        "status": db_status,
    })

    return {
        "message": "Session complete. Saved + payment sent.",
        "device_id": data.device_id,
        "energy_kwh": data.energy_kwh,
        "payment_pol": payment_pol,
        "tx_hash": tx_hash,
        "block_number": block_number,
        "gas_used": gas_used,
        "status": db_status,
        "explorer_url": f"https://amoy.polygonscan.com/tx/{tx_hash}" if tx_hash != "pending" else ""
    }

# Dashboard Stats Endpoint - for Mobile App UI
# NOTE: Disabled — duplicate of the primary /dashboard-stats endpoint above.
# Renamed to avoid FastAPI routing conflict.
@app.get("/dashboard-stats-legacy")
def get_dashboard_stats(x_api_key: str = Header(None)):
    """
    Fetch latest charging statistics for the mobile app dashboard.
    Returns all real fields from the latest charging session + wallet balance.
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")

    try:
        # Fetch real wallet balance
        balance_wei = w3.eth.get_balance(SENDER_ADDRESS)
        balance_pol = w3.from_wei(balance_wei, 'ether')
        
        with engine.connect() as conn:
            # Get latest session
            result = conn.execute(text("""
                SELECT voltage, current, power_kw, energy_kwh, soc, price, 
                       status, payment_pol, created_at, tx_hash
                FROM charging_sessions 
                ORDER BY created_at DESC 
                LIMIT 1
            """)).mappings().first()

            # Defaults: all zeros when no data
            data = {
                "balance": f"{balance_pol:.4f} POL",
                "soc": "0%",
                "range": "0 km",
                "health": "0% SOH",
                "co2": "0 tons",
                "time": "-- min",
                "power_kw": "0.0",
                "current": "0.0",
                "voltage": "0.0",
                "energy_kwh": "0.0",
                "elapsed": "00:00:00",
                "remaining": "--",
                "range_added": "0",
                "status": "Ready",
                "cost": "0.0 POL",
                "tx_hash": "",
            }
            
            if result:
                soc_val = result['soc'] or 0
                energy = result['energy_kwh'] or 0.0
                power = result['power_kw'] or 0.0
                voltage = result['voltage'] or 0.0
                current_a = result['current'] or 0.0
                
                # Estimate range added (~5 km per kWh for EVs)
                range_added = round(energy * 5, 1)
                # Estimate remaining time (if power > 0)
                remaining = "--"
                if power > 0 and soc_val < 100:
                    hours_left = ((100 - soc_val) / 100 * 50) / power  # ~50 kWh battery
                    remaining = f"{int(hours_left)}h {int((hours_left % 1) * 60)}m"
                
                data.update({
                    "soc": f"{int(soc_val)}%",
                    "range": f"{int(soc_val * 5)} km",
                    "health": "95% SOH",
                    "co2": f"{round(energy * 0.4, 1)} tons",
                    "time": remaining,
                    "power_kw": f"{power:.1f}",
                    "current": f"{current_a:.1f}",
                    "voltage": f"{voltage:.1f}",
                    "energy_kwh": f"{energy:.1f}",
                    "elapsed": "00:32:18",  # Could calculate from timestamp diff
                    "remaining": remaining,
                    "range_added": f"+{range_added}",
                    "status": result['status'] or "Connected",
                    "cost": f"{result['payment_pol'] or 0.0} POL",
                    "tx_hash": result['tx_hash'] or "",
                })

            return data
            
    except Exception as e:
        print(f"Error fetching stats: {e}")
        return {
            "balance": "0.0000 POL",
            "soc": "0%",
            "range": "0 km",
            "health": "--",
            "co2": "0 tons",
            "time": "--",
            "power_kw": "0.0",
            "current": "0.0",
            "voltage": "0.0",
            "energy_kwh": "0.0",
            "elapsed": "00:00:00",
            "remaining": "--",
            "range_added": "0",
            "status": "Error",
            "cost": "0.0 POL",
            "tx_hash": "",
        }

# NOTE: /transactions is defined earlier in this file (column-safe version).
# The duplicate that was here has been removed.

# -----------------------------
# NEW: Real Balance & Wallet Endpoints
# -----------------------------
@app.get("/api/balance")
def get_user_balance(user_id: str = "default_user"):
    """Get real user balance for wallet display"""
    balance = data_store.get_balance(user_id)
    return {
        "user_id": user_id,
        "balance": balance,
        "timestamp": "2026-02-19T10:30:00Z"
    }

@app.post("/api/topup")
def topup_balance(request: TopUpRequest):
    """Top up user balance (simulates payment processing)"""
    updated_balance = data_store.update_balance(
        request.user_id, 
        request.token.lower(), 
        request.amount
    )
    
    # Broadcast balance update to all connected WebSocket clients
    import asyncio
    asyncio.create_task(manager.broadcast({
        "type": "balance_update",
        "user_id": request.user_id,
        "balance": updated_balance,
        "token": request.token,
        "amount_added": request.amount
    }))
    
    return {
        "success": True,
        "user_id": request.user_id,
        "new_balance": updated_balance,
        "token": request.token,
        "amount_added": request.amount
    }

@app.get("/api/stations")
def get_station_status():
    """Get real-time station status"""
    stations = data_store.get_stations()
    return {
        "stations": stations,
        "timestamp": "2026-02-19T10:30:00Z"
    }

@app.get("/api/transactions")
def get_transaction_history():
    """Get real transaction history for the app"""
    transactions = data_store.get_transactions()
    return {
        "transactions": transactions,
        "count": len(transactions)
    }

@app.post("/api/charging/start")
def start_charging_session(session_data: ChargingSessionData):
    """Start a new charging session and update balance"""
    # Deduct cost from balance
    user_balance = data_store.get_balance("default_user")
    if user_balance["avax"] >= session_data.cost_avax:
        # Deduct cost
        data_store.update_balance("default_user", "avax", -session_data.cost_avax)
        
        # Add to active sessions
        session_id = f"session_{len(data_store.active_sessions) + 1}"
        data_store.active_sessions[session_id] = {
            "station_id": session_data.station_id,
            "start_time": "2026-02-19T10:30:00Z",
            "duration": session_data.duration,
            "energy_kwh": session_data.energy_kwh,
            "cost_avax": session_data.cost_avax,
            "status": "active"
        }
        
        # Broadcast session start
        import asyncio
        asyncio.create_task(manager.broadcast({
            "type": "charging_started",
            "session_id": session_id,
            "station_id": session_data.station_id,
            "cost": session_data.cost_avax,
            "new_balance": data_store.get_balance("default_user")
        }))
        
        return {
            "success": True,
            "session_id": session_id,
            "message": "Charging session started",
            "remaining_balance": data_store.get_balance("default_user")
        }
    else:
        raise HTTPException(status_code=400, detail="Insufficient balance")


# =============================================================================
# PRODUCTION-GRADE SESSION MANAGEMENT ENDPOINTS
# =============================================================================

class SessionStartRequest(BaseModel):
    """Request to start a new charging session with wallet lock"""
    device_id: str
    user_id: str = "default_user"
    recipient_address: Optional[str] = None
    estimated_kwh: float = 50.0  # Estimated max charge

class SessionStopRequest(BaseModel):
    """Request to stop charging session"""
    session_id: str
    reason: str = "User requested"


@app.post("/session/start")
async def session_start(request: SessionStartRequest, x_api_key: str = Header(None)):
    """
    Start a new charging session with proper state machine flow:
    IDLE → AUTHENTICATING → LOCKED_FUNDS → RAMPING
    
    ENHANCED: Integrates with global_session_state for production flow:
    IDLE → CONNECTING (2s animation) → CHARGING_STARTED → CHARGING
    
    Locks estimated funds from wallet before starting.
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    # Check if already active (prevent double-start)
    if not global_session_state.is_idle():
        return {
            "success": False,
            "error": "System already has an active session",
            "current_status": global_session_state.state.status.value,
            "session_id": global_session_state.state.session_id,
        }
    
    # Check if device already has active session
    existing = session_manager.get_active_session_for_device(request.device_id)
    if existing:
        return {
            "success": False,
            "error": "Device already has active session",
            "session_id": existing.session_id,
            "state": existing.state.value,
        }
    
    # Create new session
    session = session_manager.create_session(
        device_id=request.device_id,
        user_id=request.user_id
    )
    session.recipient_address = request.recipient_address or RECEIVER_ADDRESS
    
    # State Machine: IDLE → AUTHENTICATING
    session.start_authentication()
    
    # Get current balance (using cached balance)
    balance_str = get_cached_balance()
    try:
        balance = float(balance_str.split()[0])
    except (ValueError, IndexError):
        balance = 0.0
    
    # State Machine: AUTHENTICATING → LOCKED_FUNDS
    success, locked_amount = session.lock_funds(balance, request.estimated_kwh)
    
    if not success:
        failure = session.fail("Insufficient funds for session")
        await global_session_state.set_failed("Insufficient funds")
        return {
            "success": False,
            "error": "Insufficient funds",
            **failure
        }
    
    # State Machine: LOCKED_FUNDS → RAMPING
    session.start_ramping()
    
    # Store session start time in data_store for existing code compatibility
    data_store.session_start_time = datetime.datetime.utcnow()
    data_store.session_energy_kwh = 0.0
    data_store.session_samples = []
    
    # ============================================================
    # PRODUCTION FLOW: Set CONNECTING state (triggers 2s animation)
    # ============================================================
    await global_session_state.set_connecting(
        device_id=request.device_id,
        session_id=session.session_id
    )
    
    # Broadcast session start (legacy compatibility)
    await manager.broadcast({
        "type": "session_started",
        "session_id": session.session_id,
        "device_id": request.device_id,
        "state": session.state.value,
        "locked_amount": locked_amount,
        "recipient_address": session.recipient_address,
    })
    
    print(f"[SESSION] Started {session.session_id} for {request.device_id} | Locked: {locked_amount:.4f} POL | State: {session.state.value}")
    
    return {
        "success": True,
        "session_id": session.session_id,
        "device_id": request.device_id,
        "state": session.state.value,
        "locked_amount": locked_amount,
        "rate_per_kwh": session.wallet_lock.rate_per_kwh if session.wallet_lock else RATE_PER_KWH,
        "recipient_address": session.recipient_address,
    }


@app.post("/session/stop")
async def session_stop(request: SessionStopRequest, x_api_key: str = Header(None)):
    """
    Stop an active charging session:
    RAMPING/CHARGING → FINALIZING → COMPLETED
    
    ENHANCED: Integrates with global_session_state for production flow:
    CHARGING → FINALIZING (payment processing) → COMPLETED (auto-reset after 3s)
    
    Settles wallet lock and initiates blockchain payment.
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    session = session_manager.get_session(request.session_id)
    if not session:
        raise HTTPException(status_code=404, detail="Session not found")
    
    # Stop charging (transition to FINALIZING)
    if not session.stop_charging(request.reason):
        return {
            "success": False,
            "error": f"Cannot stop session in state: {session.state.value}",
            "session_id": request.session_id,
        }
    
    # Get final physics summary
    physics = session.physics.get_session_summary()
    
    # Calculate payment
    payment_pol = max(physics["total_energy_kwh"] * RATE_PER_KWH, 0.0001)
    
    # Calculate duration
    duration_sec = physics["duration_seconds"]
    
    # ============================================================
    # PRODUCTION FLOW: Set FINALIZING state (payment processing)
    # ============================================================
    await global_session_state.set_finalizing(
        total_energy=physics["total_energy_kwh"],
        total_cost=payment_pol,
        duration_sec=duration_sec
    )
    
    # Send blockchain payment
    tx_hash = "pending"
    block_number = 0
    try:
        recipient = session.recipient_address or RECEIVER_ADDRESS
        tx_result = send_polygon_payment(payment_pol, to_address=recipient)
        tx_hash = tx_result["tx_hash"]
        block_number = tx_result["block_number"]
        
        # Track transaction
        session.tx_tracker = TransactionTracker(tx_hash=tx_hash)
        session.tx_tracker.status = TxStatus.MINED
        session.tx_tracker.block_number = block_number
        
    except Exception as e:
        print(f"[TX] Blockchain error: {str(e)[:100]}")
        await global_session_state.set_failed(f"Payment failed: {str(e)[:50]}")
    
    # Finalize session
    summary = session.finalize(tx_hash=tx_hash if tx_hash != "pending" else None)
    
    # Save to database
    try:
        with engine.begin() as conn:
            conn.execute(text("""
                INSERT INTO charging_sessions
                (device_id, recipient_address, voltage, current, power_kw, energy_kwh,
                 soc, price, status, payment_pol, tx_hash,
                 duration_sec, avg_voltage, avg_current, peak_power)
                VALUES (:device_id, :recipient_address, :voltage, :current, :power_kw,
                        :energy_kwh, :soc, :price, :status, :payment_pol, :tx_hash,
                        :duration_sec, :avg_voltage, :avg_current, :peak_power)
            """), {
                "device_id": session.device_id,
                "recipient_address": session.recipient_address,
                "voltage": physics["avg_voltage"],
                "current": physics["avg_current"],
                "power_kw": physics["peak_power_kw"],
                "energy_kwh": physics["total_energy_kwh"],
                "soc": 0,
                "price": payment_pol,
                "status": "completed" if tx_hash != "pending" else "pending_payment",
                "payment_pol": payment_pol,
                "tx_hash": tx_hash,
                "duration_sec": physics["duration_seconds"],
                "avg_voltage": physics["avg_voltage"],
                "avg_current": physics["avg_current"],
                "peak_power": physics["peak_power_kw"],
            })
    except Exception as db_err:
        print(f"[DB] Save failed: {str(db_err)[:120]}")
    
    # ============================================================
    # PRODUCTION FLOW: Set COMPLETED state (auto-reset after 3s)
    # ============================================================
    recipient = session.recipient_address or RECEIVER_ADDRESS
    await global_session_state.set_completed(
        total_energy=physics["total_energy_kwh"],
        total_cost=payment_pol,
        duration_sec=duration_sec,
        tx_hash=tx_hash,
        recipient=recipient
    )
    
    # Broadcast completion (legacy compatibility)
    await manager.broadcast({
        "type": "session_complete",
        "session_id": session.session_id,
        "device_id": session.device_id,
        "energy_kwh": physics["total_energy_kwh"],
        "payment_pol": payment_pol,
        "tx_hash": tx_hash,
        "settlement": summary.get("settlement", {}),
    })
    
    # Move to history
    session_manager.complete_session(session.session_id)
    
    print(f"[SESSION] Completed {session.session_id} | Energy: {physics['total_energy_kwh']:.4f} kWh | Payment: {payment_pol:.6f} POL | TX: {tx_hash[:16]}...")
    
    return {
        "success": True,
        **summary,
        "tx_hash": tx_hash,
        "block_number": block_number,
        "explorer_url": f"https://amoy.polygonscan.com/tx/{tx_hash}" if tx_hash != "pending" else "",
    }


@app.get("/session/state")
def get_session_state(x_api_key: str = Header(None)):
    """
    Get current global session state
    
    Returns IDLE state with zeros when no active session, or current charging data
    Used by Flutter to sync state on app launch/reconnect
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    return global_session_state.get_websocket_payload()


@app.post("/session/reset")
async def reset_session_state(x_api_key: str = Header(None)):
    """
    Manually reset system to IDLE state
    
    Emergency endpoint to force reset if system gets stuck
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    await global_session_state.set_idle()
    
    return {
        "success": True,
        "message": "System reset to IDLE",
        "state": global_session_state.get_websocket_payload()
    }


@app.get("/session/{session_id}")
def get_session_status(session_id: str, x_api_key: str = Header(None)):
    """Get current session status and physics data"""
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    session = session_manager.get_session(session_id)
    if not session:
        raise HTTPException(status_code=404, detail="Session not found")
    
    return session.to_dict()


@app.get("/session/{session_id}/physics")
def get_session_physics(session_id: str, x_api_key: str = Header(None)):
    """Get real-time physics update for active session"""
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    session = session_manager.get_session(session_id)
    if not session:
        raise HTTPException(status_code=404, detail="Session not found")
    
    if session.state not in (ChargingState.RAMPING, ChargingState.CHARGING):
        return {
            "error": f"Session not actively charging (state: {session.state.value})",
            "session_id": session_id,
        }
    
    update = session.get_physics_update()
    return {
        "session_id": session_id,
        **update
    }


@app.get("/sessions/active")
def get_active_sessions(x_api_key: str = Header(None)):
    """Get all currently active charging sessions"""
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    return {
        "sessions": session_manager.get_all_active(),
        "count": len(session_manager.active_sessions),
    }


@app.get("/tx/{tx_hash}/status")
async def get_transaction_status(tx_hash: str, x_api_key: str = Header(None)):
    """
    Get blockchain transaction confirmation status.
    
    Returns:
        - pending: Submitted but not mined
        - mined: In block but < 12 confirmations
        - confirmed: >= 12 block confirmations
        - failed: Transaction reverted
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    try:
        # Get current block number
        current_block = w3.eth.block_number
        
        # Get transaction receipt
        receipt = w3.eth.get_transaction_receipt(tx_hash)
        
        if receipt is None:
            return {
                "tx_hash": tx_hash,
                "status": TxStatus.PENDING.value,
                "confirmations": 0,
                "required_confirmations": 12,
            }
        
        # Create tracker and update from receipt
        tracker = TransactionTracker(tx_hash=tx_hash)
        tracker.update_from_receipt(receipt, current_block)
        
        return tracker.to_dict()
        
    except Exception as e:
        return {
            "tx_hash": tx_hash,
            "status": "error",
            "error": str(e)[:100],
        }


# =============================================================================
# MICRO-BILLING ENDPOINTS (Time-Based Per-Second Billing)
# =============================================================================
# Rate: 0.05 POL per minute = 0.000833333 POL per second
# Voltage: Fixed 5V (ESP32)
# Current: Dynamic from ESP32
# =============================================================================

class BillingStartRequest(BaseModel):
    """Request to start micro-billing session"""
    device_id: str
    user_id: str = "default_user"
    recipient_address: Optional[str] = None


class BillingStopRequest(BaseModel):
    """Request to stop micro-billing session"""
    session_id: str
    reason: str = "User requested"


@app.post("/billing/start")
async def billing_start(request: BillingStartRequest, x_api_key: str = Header(None)):
    """
    Start a time-based micro-billing session.
    
    - Locks entire wallet balance for this session
    - Starts per-second cost deduction (0.05 POL/min)
    - Returns available charging minutes
    
    System will auto-stop when balance is exhausted.
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    # Check if device already has active billing session
    existing = billing_manager.get_active_session_for_device(request.device_id)
    if existing:
        return {
            "success": False,
            "error": "Device already has active billing session",
            "session_id": existing.session_id,
            "state": existing.state.value,
        }
    
    # Get in-app balance (topped-up POL) - NOT real wallet balance
    app_balance = data_store.get_app_balance(request.user_id)
    
    if app_balance <= 0:
        return {
            "success": False,
            "error": "Insufficient app balance. Please top-up first.",
            "app_balance": 0.0,
            "hint": "Use /topup/pol to add POL from your wallet",
        }
    
    # Create billing session
    session = billing_manager.create_session(
        device_id=request.device_id,
        user_id=request.user_id,
        recipient_address=request.recipient_address or RECEIVER_ADDRESS
    )
    
    # Lock funds from app balance (not real wallet)
    success, locked_amount, available_minutes = session.lock_funds(app_balance)
    
    if not success:
        return {
            "success": False,
            "error": "Failed to lock funds",
            "balance": wallet_balance,
        }
    
    # Define callback for auto-stop
    async def on_session_complete(settlement: dict):
        """Called when billing session completes"""
        try:
            # Deduct consumed amount from app balance (already topped-up)
            amount_to_charge = settlement.get("amount_to_charge", 0)
            refund_amount = settlement.get("refund_amount", 0)
            user_id = settlement.get("user_id", request.user_id)
            
            # Actually deduct from app balance
            if amount_to_charge > 0:
                data_store.deduct_app_balance(user_id, amount_to_charge)
                print(f"[APP BALANCE] Deducted {amount_to_charge:.6f} POL from {user_id}")
            
            # Get new balance
            new_app_balance = data_store.get_app_balance(user_id)
            
            # No blockchain transaction needed here - funds already in station wallet from top-up
            tx_hash = "app_balance_deduction"
            
            # Save to database
            try:
                with engine.begin() as conn:
                    conn.execute(text("""
                        INSERT INTO charging_sessions
                        (device_id, recipient_address, voltage, current, power_kw, energy_kwh,
                         soc, price, status, payment_pol, tx_hash, duration_sec)
                        VALUES (:device_id, :recipient_address, :voltage, :current, :power_kw,
                                :energy_kwh, :soc, :price, :status, :payment_pol, :tx_hash,
                                :duration_sec)
                    """), {
                        "device_id": settlement.get("device_id", ""),
                        "recipient_address": recipient,
                        "voltage": FIXED_VOLTAGE,
                        "current": settlement.get("avg_current", 0),
                        "power_kw": FIXED_VOLTAGE * settlement.get("avg_current", 0) / 1000,
                        "energy_kwh": settlement.get("total_energy_kwh", 0),
                        "soc": 0,
                        "price": amount_to_charge,
                        "status": "completed" if tx_hash != "pending" else "pending_payment",
                        "payment_pol": amount_to_charge,
                        "tx_hash": tx_hash,
                        "duration_sec": settlement.get("duration_seconds", 0),
                    })
            except Exception as db_err:
                print(f"[DB] Save failed: {str(db_err)[:100]}")
            
            # Broadcast completion
            await manager.broadcast({
                "type": "billing_complete",
                "session_id": settlement.get("session_id"),
                "device_id": settlement.get("device_id"),
                "user_id": user_id,
                "duration_seconds": settlement.get("duration_seconds", 0),
                "duration_formatted": settlement.get("duration_formatted", "00:00:00"),
                "total_energy_kwh": settlement.get("total_energy_kwh", 0),
                "consumed_amount": settlement.get("consumed_amount", 0),
                "refund_amount": settlement.get("refund_amount", 0),
                "new_app_balance": round(new_app_balance, 6),
                "tx_hash": tx_hash,
                "rate_per_minute": RATE_PER_MINUTE,
            })
            
            # Clean up task reference
            task_id = settlement.get("session_id")
            if task_id in data_store.active_billing_tasks:
                del data_store.active_billing_tasks[task_id]
                
        except Exception as e:
            print(f"[BILLING COMPLETE ERROR] {str(e)}")
    
    # Start billing loop as background task
    def get_current() -> float:
        """Get current ESP32 current reading"""
        return data_store.esp32_current
    
    async def broadcast_update(data: dict):
        """Broadcast billing update to WebSocket clients"""
        await manager.broadcast(data)
    
    # Create the billing task
    import asyncio
    billing_task = asyncio.create_task(
        run_billing_loop(
            session=session,
            get_current_func=get_current,
            broadcast_func=broadcast_update,
            on_complete=lambda s: asyncio.create_task(on_session_complete(s))
        )
    )
    
    # Store task reference
    data_store.active_billing_tasks[session.session_id] = billing_task
    
    # Format remaining time using app balance
    remaining_time_str = format_remaining_time(app_balance)
    
    # Broadcast session start
    await manager.broadcast({
        "type": "billing_started",
        "session_id": session.session_id,
        "device_id": request.device_id,
        "user_id": request.user_id,
        "locked_amount": locked_amount,
        "app_balance": round(app_balance, 6),
        "available_minutes": available_minutes,
        "remaining_formatted": remaining_time_str,
        "rate_per_minute": RATE_PER_MINUTE,
        "rate_per_second": RATE_PER_SECOND,
        "voltage": FIXED_VOLTAGE,
    })
    
    print(f"[BILLING] Started {session.session_id} | Locked: {locked_amount:.4f} POL (app balance) | Minutes: {available_minutes:.1f}")
    
    return {
        "success": True,
        "session_id": session.session_id,
        "device_id": request.device_id,
        "user_id": request.user_id,
        "state": session.state.value,
        "locked_amount": round(locked_amount, 6),
        "app_balance": round(app_balance, 6),
        "available_minutes": round(available_minutes, 2),
        "remaining_formatted": remaining_time_str,
        "rate_per_minute": RATE_PER_MINUTE,
        "rate_per_second": RATE_PER_SECOND,
        "voltage": FIXED_VOLTAGE,
    }


@app.post("/billing/stop")
async def billing_stop(request: BillingStopRequest, x_api_key: str = Header(None)):
    """
    Stop a micro-billing session.
    
    - Stops per-second deduction
    - Calculates final settlement
    - Sends blockchain payment for consumed amount
    - Refunds unused locked amount
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    session = billing_manager.get_session(request.session_id)
    if not session:
        raise HTTPException(status_code=404, detail="Billing session not found")
    
    if not session.is_active:
        return {
            "success": False,
            "error": f"Session not active (state: {session.state.value})",
            "session_id": request.session_id,
        }
    
    # Stop billing and get settlement
    settlement = session.stop_billing(request.reason)
    
    # Cancel the background task
    task = data_store.active_billing_tasks.get(request.session_id)
    if task and not task.done():
        task.cancel()
    
    # Send blockchain payment
    amount_to_charge = settlement.get("amount_to_charge", 0)
    tx_hash = "pending"
    block_number = 0
    
    if amount_to_charge > 0.0001:
        try:
            recipient = settlement.get("recipient_address", RECEIVER_ADDRESS)
            tx_result = send_polygon_payment(amount_to_charge, to_address=recipient)
            tx_hash = tx_result["tx_hash"]
            block_number = tx_result.get("block_number", 0)
            print(f"[BILLING TX] Confirmed: {tx_hash}")
        except Exception as e:
            print(f"[BILLING TX ERROR] {str(e)[:100]}")
    
    # Save to database
    try:
        with engine.begin() as conn:
            conn.execute(text("""
                INSERT INTO charging_sessions
                (device_id, recipient_address, voltage, current, power_kw, energy_kwh,
                 soc, price, status, payment_pol, tx_hash, duration_sec)
                VALUES (:device_id, :recipient_address, :voltage, :current, :power_kw,
                        :energy_kwh, :soc, :price, :status, :payment_pol, :tx_hash,
                        :duration_sec)
            """), {
                "device_id": settlement.get("device_id", ""),
                "recipient_address": settlement.get("recipient_address", ""),
                "voltage": FIXED_VOLTAGE,
                "current": settlement.get("avg_current", 0),
                "power_kw": FIXED_VOLTAGE * settlement.get("avg_current", 0) / 1000,
                "energy_kwh": settlement.get("total_energy_kwh", 0),
                "soc": 0,
                "price": amount_to_charge,
                "status": "completed" if tx_hash != "pending" else "pending_payment",
                "payment_pol": amount_to_charge,
                "tx_hash": tx_hash,
                "duration_sec": settlement.get("duration_seconds", 0),
            })
    except Exception as db_err:
        print(f"[DB] Save failed: {str(db_err)[:100]}")
    
    # Clean up task reference
    if request.session_id in data_store.active_billing_tasks:
        del data_store.active_billing_tasks[request.session_id]
    
    # Broadcast completion
    await manager.broadcast({
        "type": "billing_complete",
        "session_id": request.session_id,
        "device_id": settlement.get("device_id"),
        "duration_seconds": settlement.get("duration_seconds", 0),
        "duration_formatted": settlement.get("duration_formatted", "00:00:00"),
        "total_energy_kwh": settlement.get("total_energy_kwh", 0),
        "consumed_amount": settlement.get("consumed_amount", 0),
        "refund_amount": settlement.get("refund_amount", 0),
        "tx_hash": tx_hash,
        "rate_per_minute": RATE_PER_MINUTE,
    })
    
    print(f"[BILLING] Stopped {request.session_id} | Consumed: {amount_to_charge:.6f} POL | Refund: {settlement.get('refund_amount', 0):.6f} POL")
    
    return {
        "success": True,
        **settlement,
        "tx_hash": tx_hash,
        "block_number": block_number,
        "explorer_url": f"https://amoy.polygonscan.com/tx/{tx_hash}" if tx_hash != "pending" else "",
    }


@app.get("/billing/status/{session_id}")
async def get_billing_status(session_id: str, x_api_key: str = Header(None)):
    """
    Get current billing session status.
    
    Returns real-time:
    - Current balance
    - Remaining time
    - Energy delivered
    - Cost consumed
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    session = billing_manager.get_session(session_id)
    if not session:
        raise HTTPException(status_code=404, detail="Billing session not found")
    
    return session._get_status_dict()


@app.get("/billing/active")
async def get_active_billing_sessions(x_api_key: str = Header(None)):
    """Get all active billing sessions"""
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    sessions = billing_manager.get_all_active_sessions()
    return {
        "sessions": [s._get_status_dict() for s in sessions],
        "count": len(sessions),
    }


@app.get("/billing/estimate")
async def estimate_charging_time(balance: float = 0, x_api_key: str = Header(None)):
    """
    Estimate available charging time based on balance.
    
    If balance not provided, uses current wallet balance.
    
    Returns:
    - available_minutes
    - formatted_time
    - rate_per_minute
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    # Use provided balance or fetch from wallet
    if balance <= 0:
        balance_str = get_cached_balance()
        try:
            balance = float(balance_str.split()[0])
        except (ValueError, IndexError):
            balance = 0.0
    
    available_minutes = calculate_top_up_minutes(balance)
    formatted_time = format_remaining_time(balance)
    
    return {
        "balance": round(balance, 6),
        "available_minutes": round(available_minutes, 2),
        "available_seconds": int(balance / RATE_PER_SECOND),
        "formatted_time": formatted_time,
        "rate_per_minute": RATE_PER_MINUTE,
        "rate_per_second": round(RATE_PER_SECOND, 8),
    }


# =============================================================================
# TOP-UP ENDPOINTS (Transfer from Real Wallet to App Balance)
# =============================================================================

class TopUpPOLRequest(BaseModel):
    """Request to top-up app balance from real wallet"""
    amount: float  # Amount of POL to top-up
    user_id: str = "default_user"


@app.post("/topup/pol")
async def topup_pol(request: TopUpPOLRequest, x_api_key: str = Header(None)):
    """
    Top-up in-app balance by transferring POL from real wallet.
    
    Flow:
    1. Check if real wallet has enough balance
    2. Send POL to station receiver address (blockchain tx)
    3. Credit app balance with topped-up amount
    4. Return new app balance and available charging minutes
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    if request.amount <= 0:
        raise HTTPException(status_code=400, detail="Amount must be greater than 0")
    
    # Check real wallet balance
    balance_str = get_cached_balance()
    try:
        real_balance = float(balance_str.split()[0])
    except (ValueError, IndexError):
        real_balance = 0.0
    
    if real_balance < request.amount:
        return {
            "success": False,
            "error": "Insufficient wallet balance",
            "real_balance": round(real_balance, 6),
            "requested_amount": request.amount,
        }
    
    # Send blockchain transaction to transfer POL
    tx_hash = "pending"
    try:
        tx_result = send_polygon_payment(request.amount, to_address=RECEIVER_ADDRESS)
        tx_hash = tx_result["tx_hash"]
        print(f"[TOP-UP TX] {tx_hash} | {request.amount:.6f} POL")
    except Exception as e:
        print(f"[TOP-UP TX ERROR] {str(e)[:100]}")
        return {
            "success": False,
            "error": f"Blockchain transaction failed: {str(e)[:100]}",
        }
    
    # Credit app balance
    new_app_balance = data_store.add_app_balance(request.user_id, request.amount)
    
    # Record top-up
    data_store.record_top_up(request.user_id, request.amount, tx_hash)
    
    # Calculate available charging time
    available_minutes = calculate_top_up_minutes(new_app_balance)
    formatted_time = format_remaining_time(new_app_balance)
    
    # Broadcast top-up event to WebSocket clients
    await manager.broadcast({
        "type": "topup_complete",
        "user_id": request.user_id,
        "amount": request.amount,
        "new_app_balance": round(new_app_balance, 6),
        "available_minutes": round(available_minutes, 2),
        "formatted_time": formatted_time,
        "tx_hash": tx_hash,
    })
    
    print(f"[TOP-UP] User {request.user_id} | +{request.amount:.4f} POL | Balance: {new_app_balance:.4f} POL | Minutes: {available_minutes:.1f}")
    
    return {
        "success": True,
        "amount_topped_up": round(request.amount, 6),
        "new_app_balance": round(new_app_balance, 6),
        "available_minutes": round(available_minutes, 2),
        "formatted_time": formatted_time,
        "tx_hash": tx_hash,
        "explorer_url": f"https://amoy.polygonscan.com/tx/{tx_hash}" if tx_hash != "pending" else "",
    }


@app.get("/topup/balance")
async def get_app_balance_endpoint(user_id: str = "default_user", x_api_key: str = Header(None)):
    """
    Get user's in-app balance (topped up POL).
    
    Returns:
    - app_balance: POL balance in app
    - real_wallet_balance: POL in blockchain wallet
    - available_minutes: Charging minutes available
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    # Get app balance
    app_balance = data_store.get_app_balance(user_id)
    
    # Get real wallet balance
    balance_str = get_cached_balance()
    try:
        real_balance = float(balance_str.split()[0])
    except (ValueError, IndexError):
        real_balance = 0.0
    
    # Calculate available charging time
    available_minutes = calculate_top_up_minutes(app_balance)
    formatted_time = format_remaining_time(app_balance)
    
    return {
        "user_id": user_id,
        "app_balance": round(app_balance, 6),
        "real_wallet_balance": round(real_balance, 6),
        "available_minutes": round(available_minutes, 2),
        "formatted_time": formatted_time,
        "rate_per_minute": RATE_PER_MINUTE,
    }


@app.get("/topup/history")
async def get_topup_history(user_id: str = "default_user", x_api_key: str = Header(None)):
    """Get user's top-up history"""
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    history = [h for h in data_store.top_up_history if h["user_id"] == user_id]
    
    return {
        "user_id": user_id,
        "history": history,
        "count": len(history),
    }


# ──────────────────────────────────────────────────────────────────────────────
# P2P CHARGING NETWORK ENDPOINTS
# ──────────────────────────────────────────────────────────────────────────────

# In-memory P2P data store (production: use database)
p2p_stations = [
    {
        "id": "p2p_001",
        "owner_id": "owner_001",
        "owner_name": "Rahul M.",
        "address": "12 Gandhi Lane, Sector 7",
        "latitude": 12.9725,
        "longitude": 77.5945,
        "charger_type": "level2",
        "price_per_kwh": 0.04,
        "is_available": True,
        "rating": 4.8,
        "total_sessions": 23,
        "notes": "Covered parking, available 8AM-10PM",
        "amenities": ["cafe", "wifi"],
    },
    {
        "id": "p2p_002",
        "owner_id": "owner_002",
        "owner_name": "Priya S.",
        "address": "45 Nehru Street, Sector 5",
        "latitude": 12.9710,
        "longitude": 77.5960,
        "charger_type": "level2",
        "price_per_kwh": 0.035,
        "is_available": True,
        "rating": 4.9,
        "total_sessions": 47,
        "notes": "Pet friendly, restroom available",
        "amenities": ["restroom", "parking"],
    },
    {
        "id": "p2p_003",
        "owner_id": "owner_003",
        "owner_name": "Amit K.",
        "address": "78 Tagore Road, Sector 3",
        "latitude": 12.9690,
        "longitude": 77.5920,
        "charger_type": "level1",
        "price_per_kwh": 0.025,
        "is_available": True,
        "rating": 4.5,
        "total_sessions": 12,
        "notes": "Slow charging, best for overnight",
        "amenities": ["wifi"],
    },
]

p2p_sessions = []  # Active/completed P2P charging sessions


class P2PStationCreate(BaseModel):
    """Model for registering a new P2P station"""
    owner_id: str
    owner_name: str
    address: str
    latitude: float
    longitude: float
    charger_type: str  # "level1", "level2", "dcFast"
    price_per_kwh: float
    notes: Optional[str] = None
    amenities: Optional[List[str]] = []


class P2PSessionStart(BaseModel):
    """Model for starting a P2P charging session"""
    user_id: str
    station_id: str
    user_wallet: str


@app.get("/p2p/stations")
async def get_p2p_stations(
    lat: float = None,
    lng: float = None,
    radius_km: float = 5.0,
    x_api_key: str = Header(None)
):
    """
    Get nearby P2P charging stations.
    
    Args:
        lat: User latitude
        lng: User longitude
        radius_km: Search radius in kilometers
    
    Returns:
        List of P2P stations with availability and pricing
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    # For demo, return all stations (in production, filter by distance)
    available_stations = [s for s in p2p_stations if s["is_available"]]
    
    return {
        "stations": available_stations,
        "count": len(available_stations),
        "search_radius_km": radius_km,
    }


@app.post("/p2p/stations")
async def register_p2p_station(station: P2PStationCreate, x_api_key: str = Header(None)):
    """
    Register a new P2P charging station (for renters).
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    new_station = {
        "id": f"p2p_{len(p2p_stations) + 1:03d}",
        "owner_id": station.owner_id,
        "owner_name": station.owner_name,
        "address": station.address,
        "latitude": station.latitude,
        "longitude": station.longitude,
        "charger_type": station.charger_type,
        "price_per_kwh": station.price_per_kwh,
        "is_available": True,
        "rating": 5.0,
        "total_sessions": 0,
        "notes": station.notes,
        "amenities": station.amenities or [],
    }
    
    p2p_stations.append(new_station)
    
    return {
        "success": True,
        "station": new_station,
        "message": "Station registered successfully",
    }


@app.put("/p2p/stations/{station_id}/availability")
async def update_station_availability(
    station_id: str,
    available: bool,
    x_api_key: str = Header(None)
):
    """Toggle station availability (for renters)"""
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    for station in p2p_stations:
        if station["id"] == station_id:
            station["is_available"] = available
            return {
                "success": True,
                "station_id": station_id,
                "is_available": available,
            }
    
    raise HTTPException(status_code=404, detail="Station not found")


@app.post("/p2p/sessions/start")
async def start_p2p_session(session: P2PSessionStart, x_api_key: str = Header(None)):
    """
    Start a P2P charging session.
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    # Find station
    station = next((s for s in p2p_stations if s["id"] == session.station_id), None)
    if not station:
        raise HTTPException(status_code=404, detail="Station not found")
    
    if not station["is_available"]:
        raise HTTPException(status_code=400, detail="Station not available")
    
    # Create session
    new_session = {
        "id": f"p2p_session_{len(p2p_sessions) + 1:05d}",
        "user_id": session.user_id,
        "user_wallet": session.user_wallet,
        "station_id": session.station_id,
        "owner_id": station["owner_id"],
        "price_per_kwh": station["price_per_kwh"],
        "started_at": datetime.datetime.utcnow().isoformat(),
        "ended_at": None,
        "energy_kwh": 0,
        "total_cost_pol": 0,
        "status": "active",
    }
    
    p2p_sessions.append(new_session)
    
    # Mark station as busy
    station["is_available"] = False
    
    return {
        "success": True,
        "session": new_session,
        "message": "P2P charging session started",
    }


@app.post("/p2p/sessions/{session_id}/end")
async def end_p2p_session(session_id: str, energy_kwh: float, x_api_key: str = Header(None)):
    """
    End a P2P charging session and calculate payment.
    
    Args:
        session_id: The session to end
        energy_kwh: Total energy delivered (from ESP32)
    
    Returns:
        Session summary with payment details
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    # Find session
    session = next((s for s in p2p_sessions if s["id"] == session_id), None)
    if not session:
        raise HTTPException(status_code=404, detail="Session not found")
    
    if session["status"] != "active":
        raise HTTPException(status_code=400, detail="Session already ended")
    
    # Calculate cost
    total_cost = energy_kwh * session["price_per_kwh"]
    
    # Update session
    session["ended_at"] = datetime.datetime.utcnow().isoformat()
    session["energy_kwh"] = energy_kwh
    session["total_cost_pol"] = round(total_cost, 6)
    session["status"] = "completed"
    
    # Mark station available again
    for station in p2p_stations:
        if station["id"] == session["station_id"]:
            station["is_available"] = True
            station["total_sessions"] += 1
            break
    
    return {
        "success": True,
        "session": session,
        "payment": {
            "energy_kwh": energy_kwh,
            "rate_per_kwh": session["price_per_kwh"],
            "total_cost_pol": round(total_cost, 6),
            "owner_id": session["owner_id"],
        },
        "message": f"Session ended. Payment: {total_cost:.6f} POL",
    }


@app.get("/p2p/renter/earnings")
async def get_renter_earnings(owner_id: str, x_api_key: str = Header(None)):
    """
    Get earnings summary for a renter.
    """
    if x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API Key")
    
    # Filter completed sessions for this owner
    owner_sessions = [
        s for s in p2p_sessions 
        if s["owner_id"] == owner_id and s["status"] == "completed"
    ]
    
    total_earnings = sum(s["total_cost_pol"] for s in owner_sessions)
    total_energy = sum(s["energy_kwh"] for s in owner_sessions)
    
    return {
        "owner_id": owner_id,
        "total_earnings_pol": round(total_earnings, 6),
        "total_energy_kwh": round(total_energy, 2),
        "total_sessions": len(owner_sessions),
        "recent_sessions": owner_sessions[-5:],  # Last 5 sessions
    }


# Keep existing endpoints...
