"""
Time-Based Micro-Billing Engine for EV Charging
=================================================
Implements real-time per-second billing with:
- Fixed 5V voltage (ESP32 setup)
- Dynamic current from ESP32
- Rate: 0.05 POL per minute (0.000833333 POL per second)
- Real-time balance deduction every second
- Auto-stop when wallet balance reaches zero
- Available charging minutes calculation

Version: 1.0.0
"""

import asyncio
import time
from enum import Enum
from dataclasses import dataclass, field
from typing import Optional, Dict, Callable, List, Awaitable, Any
from datetime import datetime


# =============================================================================
# CONSTANTS
# =============================================================================

# Charging parameters
FIXED_VOLTAGE = 5.0  # Volts (constant ESP32 setup)
RATE_PER_MINUTE = 0.05  # POL per minute
RATE_PER_SECOND = RATE_PER_MINUTE / 60.0  # 0.000833333... POL per second

# Auto-stop conditions
ZERO_CURRENT_TIMEOUT_SEC = 5  # Stop if current is 0 for this many seconds


# =============================================================================
# BILLING SESSION STATE
# =============================================================================

class BillingState(str, Enum):
    """Billing session states"""
    IDLE = "idle"
    LOCKED = "locked"           # Funds locked, ready to start
    CHARGING = "charging"       # Active billing every second
    PAUSED = "paused"           # Temporarily paused (not deducting)
    FINALIZING = "finalizing"   # Settlement in progress
    COMPLETED = "completed"     # Session ended successfully
    FAILED = "failed"           # Session failed


@dataclass
class PowerReading:
    """Single power reading from ESP32"""
    voltage: float = FIXED_VOLTAGE
    current: float = 0.0
    timestamp: datetime = field(default_factory=datetime.utcnow)
    
    @property
    def power_watts(self) -> float:
        """Power in Watts: P = V × I"""
        return self.voltage * self.current
    
    @property
    def power_kw(self) -> float:
        """Power in kW: P = (V × I) / 1000"""
        return self.power_watts / 1000.0


# =============================================================================
# MICRO-BILLING SESSION
# =============================================================================

@dataclass
class MicroBillingSession:
    """
    Manages time-based micro-billing for a charging session.
    
    Features:
    - Locked funds at session start
    - Per-second cost deduction (0.05 POL/min)
    - Real-time energy calculation
    - Auto-stop on zero balance
    - Remaining time calculation
    """
    
    session_id: str
    user_id: str = "default_user"
    device_id: str = ""
    recipient_address: str = ""
    
    # State
    state: BillingState = BillingState.IDLE
    
    # Wallet management
    initial_balance: float = 0.0           # Balance at session start
    locked_amount: float = 0.0             # Amount locked for this session
    consumed_amount: float = 0.0           # Total POL consumed so far
    current_balance: float = 0.0           # Remaining balance (locked - consumed)
    
    # Timing
    started_at: Optional[datetime] = None
    stopped_at: Optional[datetime] = None
    last_tick_at: Optional[datetime] = None
    elapsed_seconds: int = 0
    
    # Energy tracking (calculated from power × time)
    total_energy_kwh: float = 0.0
    
    # Power readings
    last_reading: Optional[PowerReading] = None
    zero_current_start: Optional[datetime] = None  # For auto-stop detection
    
    # Callbacks
    _on_balance_update: Optional[Callable] = None
    _on_auto_stop: Optional[Callable] = None
    
    # Billing loop task
    _billing_task: Optional[asyncio.Task] = None
    _running: bool = False
    
    def set_callbacks(
        self,
        on_balance_update: Optional[Callable] = None,
        on_auto_stop: Optional[Callable] = None
    ) -> None:
        """Set callback functions for real-time events"""
        self._on_balance_update = on_balance_update
        self._on_auto_stop = on_auto_stop
    
    def calculate_available_minutes(self, balance: float) -> float:
        """
        Calculate available charging minutes based on balance.
        available_minutes = balance / 0.05
        """
        if RATE_PER_MINUTE <= 0:
            return float('inf')
        return balance / RATE_PER_MINUTE
    
    def calculate_remaining_seconds(self) -> int:
        """Calculate remaining charging seconds based on current balance"""
        if RATE_PER_SECOND <= 0:
            return 999999
        return int(self.current_balance / RATE_PER_SECOND)
    
    def lock_funds(self, wallet_balance: float) -> tuple[bool, float, float]:
        """
        Lock the entire wallet balance for this session.
        
        Returns:
            (success, locked_amount, available_minutes)
        """
        if wallet_balance <= 0:
            self.state = BillingState.FAILED
            return False, 0.0, 0.0
        
        self.initial_balance = wallet_balance
        self.locked_amount = wallet_balance
        self.current_balance = wallet_balance
        self.consumed_amount = 0.0
        self.state = BillingState.LOCKED
        
        available_minutes = self.calculate_available_minutes(wallet_balance)
        
        return True, self.locked_amount, available_minutes
    
    def start_billing(self) -> bool:
        """Start the billing session"""
        if self.state != BillingState.LOCKED:
            return False
        
        self.state = BillingState.CHARGING
        self.started_at = datetime.utcnow()
        self.last_tick_at = self.started_at
        self.elapsed_seconds = 0
        self._running = True
        
        return True
    
    def tick(self, current_amps: float = 0.0) -> dict:
        """
        Process one billing tick (called every second).
        
        Deducts cost from balance and accumulates energy.
        
        Args:
            current_amps: Current reading from ESP32
            
        Returns:
            Dictionary with all updated values
        """
        now = datetime.utcnow()
        
        if self.state != BillingState.CHARGING:
            return self._get_status_dict()
        
        # Calculate time delta
        if self.last_tick_at:
            dt = (now - self.last_tick_at).total_seconds()
        else:
            dt = 1.0
        
        self.last_tick_at = now
        self.elapsed_seconds += int(dt)
        
        # Power/Energy calculation
        reading = PowerReading(
            voltage=FIXED_VOLTAGE,
            current=current_amps,
            timestamp=now
        )
        self.last_reading = reading
        
        # Energy for this interval: E = P × t / 3600
        energy_this_tick = reading.power_kw * (dt / 3600.0)
        self.total_energy_kwh += energy_this_tick
        
        # Cost for this tick (time-based, not energy-based)
        cost_this_tick = RATE_PER_SECOND * dt
        
        # Deduct from balance
        if self.current_balance >= cost_this_tick:
            self.current_balance -= cost_this_tick
            self.consumed_amount += cost_this_tick
        else:
            # Balance exhausted - consume remaining and trigger auto-stop
            self.consumed_amount += self.current_balance
            self.current_balance = 0.0
            self._trigger_auto_stop("Balance exhausted")
        
        # Check for zero current auto-stop
        if current_amps == 0:
            if self.zero_current_start is None:
                self.zero_current_start = now
            elif (now - self.zero_current_start).total_seconds() >= ZERO_CURRENT_TIMEOUT_SEC:
                self._trigger_auto_stop("No current for 5 seconds")
        else:
            self.zero_current_start = None
        
        # Trigger balance update callback
        if self._on_balance_update:
            try:
                self._on_balance_update(self._get_status_dict())
            except Exception:
                pass
        
        return self._get_status_dict()
    
    def _trigger_auto_stop(self, reason: str) -> None:
        """Trigger auto-stop condition"""
        self._running = False
        self.state = BillingState.FINALIZING
        
        if self._on_auto_stop:
            try:
                self._on_auto_stop(reason, self._get_status_dict())
            except Exception:
                pass
    
    def stop_billing(self, reason: str = "User requested") -> dict:
        """
        Stop the billing session.
        
        Returns:
            Settlement dictionary
        """
        self._running = False
        self.stopped_at = datetime.utcnow()
        self.state = BillingState.FINALIZING
        
        return self.finalize()
    
    def finalize(self) -> dict:
        """
        Finalize the session and calculate settlement.
        
        Returns:
            Settlement details including refund
        """
        self.state = BillingState.COMPLETED
        
        refund_amount = max(0.0, self.locked_amount - self.consumed_amount)
        
        return {
            "session_id": self.session_id,
            "user_id": self.user_id,
            "device_id": self.device_id,
            "recipient_address": self.recipient_address,
            
            # Timing
            "started_at": self.started_at.isoformat() if self.started_at else None,
            "stopped_at": self.stopped_at.isoformat() if self.stopped_at else None,
            "duration_seconds": self.elapsed_seconds,
            "duration_formatted": self._format_duration(self.elapsed_seconds),
            
            # Energy
            "total_energy_kwh": round(self.total_energy_kwh, 6),
            "voltage": FIXED_VOLTAGE,
            "avg_current": self.last_reading.current if self.last_reading else 0.0,
            
            # Billing
            "initial_balance": round(self.initial_balance, 8),
            "locked_amount": round(self.locked_amount, 8),
            "consumed_amount": round(self.consumed_amount, 8),
            "refund_amount": round(refund_amount, 8),
            "rate_per_minute": RATE_PER_MINUTE,
            
            # For blockchain transaction
            "amount_to_charge": round(self.consumed_amount, 8),
        }
    
    def _get_status_dict(self) -> dict:
        """Get current status as dictionary"""
        remaining_seconds = self.calculate_remaining_seconds()
        remaining_minutes = remaining_seconds / 60.0
        
        return {
            "session_id": self.session_id,
            "state": self.state.value,
            
            # Current readings
            "voltage": FIXED_VOLTAGE,
            "current": self.last_reading.current if self.last_reading else 0.0,
            "power_kw": self.last_reading.power_kw if self.last_reading else 0.0,
            
            # Energy
            "energy_kwh": round(self.total_energy_kwh, 6),
            
            # Timing
            "elapsed_seconds": self.elapsed_seconds,
            "elapsed_formatted": self._format_duration(self.elapsed_seconds),
            "remaining_seconds": remaining_seconds,
            "remaining_formatted": self._format_duration(remaining_seconds),
            "remaining_minutes": round(remaining_minutes, 2),
            
            # Balance
            "initial_balance": round(self.initial_balance, 8),
            "current_balance": round(self.current_balance, 8),
            "consumed_amount": round(self.consumed_amount, 8),
            
            # Rate
            "rate_per_minute": RATE_PER_MINUTE,
            "rate_per_second": RATE_PER_SECOND,
        }
    
    @staticmethod
    def _format_duration(seconds: int) -> str:
        """Format seconds as HH:MM:SS"""
        h = seconds // 3600
        m = (seconds % 3600) // 60
        s = seconds % 60
        return f"{h:02d}:{m:02d}:{s:02d}"
    
    @property
    def is_active(self) -> bool:
        """Check if session is actively billing"""
        return self.state == BillingState.CHARGING and self._running


# =============================================================================
# BILLING MANAGER (Singleton)
# =============================================================================

class BillingManager:
    """
    Manages all active billing sessions.
    Singleton pattern for global access.
    """
    
    _instance: Optional['BillingManager'] = None
    _sessions: Dict[str, MicroBillingSession]
    _session_counter: int
    
    def __new__(cls) -> 'BillingManager':
        if cls._instance is None:
            instance = super().__new__(cls)
            instance._sessions = {}
            instance._session_counter = 0
            cls._instance = instance
        return cls._instance
    
    def create_session(
        self,
        device_id: str,
        user_id: str = "default_user",
        recipient_address: str = ""
    ) -> MicroBillingSession:
        """Create a new billing session"""
        self._session_counter += 1
        session_id = f"billing_{device_id}_{self._session_counter}_{int(time.time())}"
        
        session = MicroBillingSession(
            session_id=session_id,
            user_id=user_id,
            device_id=device_id,
            recipient_address=recipient_address
        )
        
        self._sessions[session_id] = session
        return session
    
    def get_session(self, session_id: str) -> Optional[MicroBillingSession]:
        """Get session by ID"""
        return self._sessions.get(session_id)
    
    def get_active_session_for_device(self, device_id: str) -> Optional[MicroBillingSession]:
        """Get active session for a device"""
        for session in self._sessions.values():
            if session.device_id == device_id and session.is_active:
                return session
        return None
    
    def get_all_active_sessions(self) -> List[MicroBillingSession]:
        """Get all active billing sessions"""
        return [s for s in self._sessions.values() if s.is_active]
    
    def end_session(self, session_id: str, reason: str = "User requested") -> Optional[dict]:
        """End a session and return settlement"""
        session = self._sessions.get(session_id)
        if session and session.is_active:
            return session.stop_billing(reason)
        return None
    
    def cleanup_completed_sessions(self, max_age_hours: int = 24) -> int:
        """Remove completed sessions older than max_age_hours"""
        cutoff = datetime.utcnow()
        removed = 0
        
        to_remove = []
        for session_id, session in self._sessions.items():
            if session.state in (BillingState.COMPLETED, BillingState.FAILED):
                if session.stopped_at:
                    age_hours = (cutoff - session.stopped_at).total_seconds() / 3600
                    if age_hours > max_age_hours:
                        to_remove.append(session_id)
        
        for session_id in to_remove:
            del self._sessions[session_id]
            removed += 1
        
        return removed


# Global singleton instance
billing_manager = BillingManager()


# =============================================================================
# ASYNC BILLING LOOP
# =============================================================================

async def run_billing_loop(
    session: MicroBillingSession,
    get_current_func: Callable[[], float],
    broadcast_func: Callable[[dict], Awaitable[Any]],
    on_complete: Optional[Callable[[dict], Any]] = None
) -> dict:
    """
    Async billing loop that runs every second.
    
    Args:
        session: The billing session to run
        get_current_func: Function that returns current ESP32 current reading
        broadcast_func: Function to broadcast updates via WebSocket
        on_complete: Callback when session completes
        
    Returns:
        Final settlement dictionary
    """
    if not session.start_billing():
        return {"error": "Failed to start billing"}
    
    # Define auto-stop callback
    auto_stop_reason = None
    
    def handle_auto_stop(reason: str, status: dict):
        nonlocal auto_stop_reason
        auto_stop_reason = reason
    
    session.set_callbacks(on_auto_stop=handle_auto_stop)
    
    try:
        while session.is_active:
            # Get current reading from ESP32
            current_amps = get_current_func()
            
            # Process billing tick
            status = session.tick(current_amps)
            
            # Broadcast update to WebSocket clients
            broadcast_data = {
                "type": "billing_update",
                **status,
            }
            
            try:
                await broadcast_func(broadcast_data)
            except Exception:
                pass
            
            # Check for auto-stop
            if auto_stop_reason:
                print(f"⚠️ Auto-stop triggered: {auto_stop_reason}")
                break
            
            # Wait 1 second
            await asyncio.sleep(1)
    
    except asyncio.CancelledError:
        print(f"⚡ Billing loop cancelled for session {session.session_id}")
    except Exception as e:
        print(f"❌ Billing loop error: {e}")
        session.state = BillingState.FAILED
    
    # Finalize session
    settlement = session.finalize()
    
    # Call completion callback
    if on_complete:
        try:
            on_complete(settlement)
        except Exception:
            pass
    
    return settlement


# =============================================================================
# UTILITY FUNCTIONS
# =============================================================================

def calculate_top_up_minutes(amount_pol: float) -> float:
    """
    Calculate how many minutes a top-up amount will provide.
    
    Args:
        amount_pol: POL amount to top up
        
    Returns:
        Number of charging minutes
    """
    return amount_pol / RATE_PER_MINUTE


def calculate_required_balance(minutes: float) -> float:
    """
    Calculate required balance for desired charging minutes.
    
    Args:
        minutes: Desired charging minutes
        
    Returns:
        Required POL balance
    """
    return minutes * RATE_PER_MINUTE


def format_remaining_time(balance: float) -> str:
    """
    Format remaining charging time based on balance.
    
    Args:
        balance: Current POL balance
        
    Returns:
        Formatted time string (e.g., "1h 30m" or "45m 20s")
    """
    total_seconds = int(balance / RATE_PER_SECOND)
    
    hours = total_seconds // 3600
    minutes = (total_seconds % 3600) // 60
    seconds = total_seconds % 60
    
    if hours > 0:
        return f"{hours}h {minutes:02d}m"
    elif minutes > 0:
        return f"{minutes}m {seconds:02d}s"
    else:
        return f"{seconds}s"
