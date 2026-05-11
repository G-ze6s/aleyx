"""
Session State Manager for Production EV Charging
=================================================
Handles IDLE → CONNECTING → CHARGING → FINALIZING → COMPLETED → IDLE flow

Features:
- Global session state tracking
- Auto-reset after COMPLETED (3 seconds)
- Zero state emission for IDLE
- WebSocket integration
- Thread-safe state management

Version: 1.0.0
"""

import asyncio
from enum import Enum
from dataclasses import dataclass, field
from typing import Optional, Dict, Callable, Awaitable
from datetime import datetime


class SessionStatus(str, Enum):
    """Production charging session states"""
    IDLE = "IDLE"
    CONNECTING = "CONNECTING"           # 2-second plug animation
    CHARGING_STARTED = "CHARGING_STARTED"
    CHARGING = "CHARGING"               # Active charging with ESP32 data
    FINALIZING = "FINALIZING"          # Payment processing
    COMPLETED = "COMPLETED"            # Transaction confirmed
    FAILED = "FAILED"                  # Error state


@dataclass
class SessionState:
    """Global session state tracking"""
    status: SessionStatus = SessionStatus.IDLE
    session_id: Optional[str] = None
    device_id: Optional[str] = None
    
    # Live data (zeros when IDLE)
    voltage: float = 0.0
    current: float = 0.0
    energy_kwh: float = 0.0
    power_kw: float = 0.0
    cost_pol: float = 0.0
    duration_sec: int = 0
    
    # Session tracking
    start_time: Optional[datetime] = None
    completed_time: Optional[datetime] = None
    
    # Final transaction data
    tx_hash: Optional[str] = None
    recipient_address: Optional[str] = None
    
    # Reset task tracking
    reset_task: Optional[asyncio.Task] = None


class GlobalSessionManager:
    """
    Production-grade global session state manager
    
    Responsibilities:
    - Track single global charging session
    - Emit IDLE state with zeros
    - Handle CONNECTING → CHARGING transition
    - Auto-reset after COMPLETED (3 seconds)
    - WebSocket broadcasting integration
    """
    
    def __init__(self):
        self.state = SessionState()
        self._broadcast_callback: Optional[Callable[[Dict], Awaitable]] = None
        self._lock = asyncio.Lock()
    
    def set_broadcast_callback(self, callback: Callable[[Dict], Awaitable]):
        """Set WebSocket broadcast callback"""
        self._broadcast_callback = callback
    
    async def _broadcast(self, data: Dict):
        """Broadcast data via WebSocket"""
        if self._broadcast_callback:
            try:
                await self._broadcast_callback(data)
            except Exception as e:
                print(f"[SESSION_STATE] Broadcast error: {e}")
    
    def get_websocket_payload(self) -> Dict:
        """Get current state as WebSocket payload"""
        return {
            "type": "live_charging",
            "status": self.state.status.value,
            "session_id": self.state.session_id,
            "device_id": self.state.device_id,
            "voltage": self.state.voltage,
            "current": self.state.current,
            "energy_kwh": self.state.energy_kwh,
            "power_kw": self.state.power_kw,
            "cost": self.state.cost_pol,
            "duration": self.state.duration_sec,
            "tx_hash": self.state.tx_hash,
            "recipient": self.state.recipient_address,
        }
    
    async def set_idle(self):
        """Set state to IDLE with zeros"""
        async with self._lock:
            self.state = SessionState(status=SessionStatus.IDLE)
            print(f"[SESSION_STATE] → IDLE")
            
            await self._broadcast(self.get_websocket_payload())
    
    async def set_connecting(self, device_id: str, session_id: str):
        """
        Set state to CONNECTING
        Triggers 2-second plug animation in Flutter
        """
        async with self._lock:
            self.state.status = SessionStatus.CONNECTING
            self.state.device_id = device_id
            self.state.session_id = session_id
            self.state.start_time = datetime.utcnow()
            
            # Reset data to zeros during connection
            self.state.voltage = 0.0
            self.state.current = 0.0
            self.state.energy_kwh = 0.0
            self.state.power_kw = 0.0
            self.state.cost_pol = 0.0
            self.state.duration_sec = 0
            
            print(f"[SESSION_STATE] → CONNECTING (device={device_id}, session={session_id})")
            
            await self._broadcast(self.get_websocket_payload())
            
            # Auto-transition to CHARGING_STARTED after 2 seconds
            asyncio.create_task(self._auto_start_charging())
    
    async def _auto_start_charging(self):
        """Auto-transition from CONNECTING to CHARGING_STARTED after 2 seconds"""
        await asyncio.sleep(2.0)
        
        async with self._lock:
            if self.state.status == SessionStatus.CONNECTING:
                self.state.status = SessionStatus.CHARGING_STARTED
                print(f"[SESSION_STATE] → CHARGING_STARTED")
                
                await self._broadcast(self.get_websocket_payload())
                
                # Immediately transition to CHARGING
                self.state.status = SessionStatus.CHARGING
                print(f"[SESSION_STATE] → CHARGING")
                
                await self._broadcast(self.get_websocket_payload())
    
    async def update_charging_data(
        self,
        voltage: float,
        current: float,
        energy_kwh: float,
        power_kw: float,
        cost_pol: float,
        duration_sec: int
    ):
        """Update live charging data and broadcast"""
        async with self._lock:
            if self.state.status not in (SessionStatus.CHARGING, SessionStatus.CHARGING_STARTED):
                return
            
            self.state.status = SessionStatus.CHARGING
            self.state.voltage = voltage
            self.state.current = current
            self.state.energy_kwh = energy_kwh
            self.state.power_kw = power_kw
            self.state.cost_pol = cost_pol
            self.state.duration_sec = duration_sec
            
            await self._broadcast(self.get_websocket_payload())
    
    async def set_finalizing(self, total_energy: float, total_cost: float, duration_sec: int):
        """Set state to FINALIZING (payment processing)"""
        async with self._lock:
            self.state.status = SessionStatus.FINALIZING
            self.state.energy_kwh = total_energy
            self.state.cost_pol = total_cost
            self.state.duration_sec = duration_sec
            
            print(f"[SESSION_STATE] → FINALIZING (energy={total_energy:.4f} kWh, cost={total_cost:.6f} POL)")
            
            await self._broadcast(self.get_websocket_payload())
    
    async def set_completed(
        self,
        total_energy: float,
        total_cost: float,
        duration_sec: int,
        tx_hash: str,
        recipient: str
    ):
        """
        Set state to COMPLETED
        Schedules auto-reset to IDLE after 3 seconds
        """
        async with self._lock:
            self.state.status = SessionStatus.COMPLETED
            self.state.energy_kwh = total_energy
            self.state.cost_pol = total_cost
            self.state.duration_sec = duration_sec
            self.state.tx_hash = tx_hash
            self.state.recipient_address = recipient
            self.state.completed_time = datetime.utcnow()
            
            print(f"[SESSION_STATE] → COMPLETED (energy={total_energy:.4f} kWh, cost={total_cost:.6f} POL, tx={tx_hash[:16]}...)")
            
            await self._broadcast(self.get_websocket_payload())
            
            # Cancel any existing reset task
            if self.state.reset_task and not self.state.reset_task.done():
                self.state.reset_task.cancel()
            
            # Schedule auto-reset after 3 seconds
            self.state.reset_task = asyncio.create_task(self._auto_reset_to_idle())
    
    async def _auto_reset_to_idle(self):
        """Auto-reset to IDLE after 3 seconds"""
        await asyncio.sleep(3.0)
        
        print(f"[SESSION_STATE] Auto-resetting to IDLE...")
        await self.set_idle()
    
    async def set_failed(self, reason: str):
        """Set state to FAILED"""
        async with self._lock:
            self.state.status = SessionStatus.FAILED
            print(f"[SESSION_STATE] → FAILED (reason={reason})")
            
            await self._broadcast({
                **self.get_websocket_payload(),
                "error": reason
            })
            
            # Reset to IDLE after 5 seconds on failure
            await asyncio.sleep(5.0)
            await self.set_idle()
    
    def is_idle(self) -> bool:
        """Check if system is in IDLE state"""
        return self.state.status == SessionStatus.IDLE
    
    def is_charging(self) -> bool:
        """Check if system is actively charging"""
        return self.state.status in (SessionStatus.CHARGING, SessionStatus.CHARGING_STARTED)
    
    def get_current_session_id(self) -> Optional[str]:
        """Get current session ID if active"""
        return self.state.session_id if not self.is_idle() else None


# Global instance
global_session_state = GlobalSessionManager()
