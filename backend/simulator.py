#!/usr/bin/env python3
"""
🔋 Aelyx EV Charging - Real-Time Data Simulator
===============================================

This script simulates real EV charging data and pushes it to the FastAPI backend
via WebSocket connections. Perfect for testing the Flutter app with live data.

Features:
- Simulates multiple charging stations
- Real-time balance updates
- Dynamic station availability
- Transaction generation
- WebSocket broadcasting

Usage:
    python simulator.py
"""

import asyncio
import json
import random
import time
import websockets
import requests
from datetime import datetime, timedelta
from typing import Dict, Any
import threading

class AelyxDataSimulator:
    def __init__(self, api_base: str = "http://localhost:8000", ws_url: str = "ws://localhost:8000/ws"):
        self.api_base = api_base
        self.ws_url = ws_url
        self.websocket = None
        self.running = False
        
        # Station configurations
        self.stations = {
            "ALPHA-7": {
                "name": "STATION ALPHA-7",
                "max_power": 150,
                "base_price": 0.45,
                "location": "Downtown Central"
            },
            "NEON-PZ": {
                "name": "NEON PLAZA HUB", 
                "max_power": 120,
                "base_price": 0.31,
                "location": "Shopping District"
            },
            "ZEN-44": {
                "name": "ZENITH SECTOR 4",
                "max_power": 200,
                "base_price": 0.92,
                "location": "Tech Quarter"
            }
        }
        
        self.session_counter = 1
        
    async def connect_websocket(self):
        """Connect to WebSocket server"""
        try:
            self.websocket = await websockets.connect(self.ws_url)
            print(f"✅ Connected to WebSocket: {self.ws_url}")
            return True
        except Exception as e:
            print(f"❌ Failed to connect to WebSocket: {e}")
            return False
    
    def generate_realistic_charging_data(self, station_id: str) -> Dict[str, Any]:
        """Generate realistic EV charging session data"""
        station = self.stations[station_id]
        
        # Realistic charging parameters
        duration_minutes = random.randint(15, 120)  # 15 min to 2 hours
        power_kw = random.uniform(50, station["max_power"])
        energy_kwh = (power_kw * duration_minutes / 60) * random.uniform(0.8, 0.95)  # Efficiency factor
        
        # Calculate costs
        cost_avax = round(energy_kwh * station["base_price"], 3)
        
        # Generate realistic electrical values
        voltage = random.uniform(380, 420)  # Typical DC fast charging voltage
        current = power_kw * 1000 / voltage  # I = P/V
        soc_start = random.randint(10, 40)   # Starting State of Charge
        soc_end = min(soc_start + random.randint(30, 60), 95)  # Ending SOC
        
        return {
            "station_id": station_id,
            "station_name": station["name"],
            "session_id": f"session_{self.session_counter}",
            "duration": f"{duration_minutes // 60}h {duration_minutes % 60}m",
            "duration_seconds": duration_minutes * 60,
            "energy_kwh": round(energy_kwh, 1),
            "power_kw": round(power_kw, 1),
            "voltage": round(voltage, 1),
            "current": round(current, 1),
            "cost_avax": cost_avax,
            "soc_start": soc_start,
            "soc_end": soc_end,
            "timestamp": datetime.now().isoformat(),
            "tx_hash": self.generate_tx_hash(),
            "status": random.choice(["confirmed", "finalized"]),
            "location": station["location"]
        }
    
    def generate_tx_hash(self) -> str:
        """Generate realistic transaction hash"""
        import hashlib
        data = f"{time.time()}{random.random()}"
        hash_obj = hashlib.sha256(data.encode())
        hex_hash = hash_obj.hexdigest()
        return f"0x{hex_hash[:8]}...{hex_hash[-8:]}"
    
    def generate_balance_update(self) -> Dict[str, Any]:
        """Generate balance update data"""
        return {
            "type": "balance_update",
            "user_id": "default_user",
            "balance": {
                "avax": round(random.uniform(80, 90), 2),
                "matic": round(random.uniform(10, 15), 2),
                "eth": round(random.uniform(1.5, 3.0), 2)
            },
            "timestamp": datetime.now().isoformat()
        }
    
    def generate_station_update(self) -> Dict[str, Any]:
        """Generate station status update"""
        station_updates = {}
        for station_id, station in self.stations.items():
            station_updates[station_id] = {
                "available": random.choice([True, True, True, False]),  # 75% available
                "power_kw": station["max_power"],
                "price_per_kwh": round(station["base_price"] * random.uniform(0.9, 1.1), 3),
                "queue_length": random.randint(0, 3),
                "estimated_wait": random.randint(0, 15) if random.random() > 0.7 else 0
            }
        
        return {
            "type": "station_status_update",
            "stations": station_updates,
            "timestamp": datetime.now().isoformat()
        }
    
    async def send_websocket_message(self, message: Dict[str, Any]):
        """Send message via WebSocket"""
        if self.websocket:
            try:
                await self.websocket.send(json.dumps(message))
                print(f"📤 Sent: {message['type']}")
            except Exception as e:
                print(f"❌ WebSocket send error: {e}")
    
    def call_api_endpoint(self, endpoint: str, method: str = "GET", data: Dict = None):
        """Call REST API endpoint"""
        url = f"{self.api_base}{endpoint}"
        try:
            if method == "GET":
                response = requests.get(url)
            elif method == "POST":
                response = requests.post(url, json=data)
            
            if response.status_code == 200:
                print(f"✅ API {method} {endpoint}: Success")
                return response.json()
            else:
                print(f"❌ API {method} {endpoint}: {response.status_code}")
        except Exception as e:
            print(f"❌ API call error: {e}")
        return None
    
    async def simulate_charging_session(self):
        """Simulate a complete charging session"""
        station_id = random.choice(list(self.stations.keys()))
        session_data = self.generate_realistic_charging_data(station_id)
        
        print(f"\n🔋 Starting charging simulation at {session_data['station_name']}")
        print(f"   Energy: {session_data['energy_kwh']} kWh")
        print(f"   Duration: {session_data['duration']}")
        print(f"   Cost: {session_data['cost_avax']} AVAX")
        
        # Send session start event
        start_event = {
            "type": "charging_session_started",
            "data": session_data
        }
        await self.send_websocket_message(start_event)
        
        # Simulate charging progress (send updates every 5 seconds)
        duration_seconds = session_data["duration_seconds"]
        update_interval = min(5, duration_seconds // 10)  # At least 10 updates
        
        for progress in range(0, duration_seconds + 1, update_interval):
            if not self.running:
                break
                
            progress_pct = min(progress / duration_seconds, 1.0)
            current_energy = session_data["energy_kwh"] * progress_pct
            current_soc = session_data["soc_start"] + (session_data["soc_end"] - session_data["soc_start"]) * progress_pct
            
            progress_event = {
                "type": "charging_progress",
                "session_id": session_data["session_id"],
                "station_id": station_id,
                "progress_percent": round(progress_pct * 100, 1),
                "current_energy": round(current_energy, 2),
                "current_soc": round(current_soc, 1),
                "elapsed_time": progress,
                "remaining_time": duration_seconds - progress,
                "instantaneous_power": session_data["power_kw"] * random.uniform(0.8, 1.1)
            }
            await self.send_websocket_message(progress_event)
            await asyncio.sleep(1)  # Wait 1 second between updates
        
        # Send session complete event
        complete_event = {
            "type": "charging_session_completed",
            "session_id": session_data["session_id"],
            "station_id": station_id,
            "final_data": session_data
        }
        await self.send_websocket_message(complete_event)
        
        print(f"✅ Charging session completed: {session_data['session_id']}")
        self.session_counter += 1
    
    async def run_continuous_simulation(self):
        """Run continuous data simulation"""
        print("🚀 Starting Aelyx Data Simulator...")
        
        # Connect to WebSocket
        if not await self.connect_websocket():
            print("❌ Cannot start simulation without WebSocket connection")
            return
        
        self.running = True
        last_balance_update = 0
        last_station_update = 0
        last_charging_session = 0
        
        try:
            while self.running:
                current_time = time.time()
                
                # Send balance updates every 30 seconds
                if current_time - last_balance_update > 30:
                    balance_update = self.generate_balance_update()
                    await self.send_websocket_message(balance_update)
                    last_balance_update = current_time
                
                # Send station updates every 45 seconds
                if current_time - last_station_update > 45:
                    station_update = self.generate_station_update()
                    await self.send_websocket_message(station_update)
                    last_station_update = current_time
                
                # Start new charging sessions every 60-180 seconds
                if current_time - last_charging_session > random.randint(60, 180):
                    # Run charging session in background
                    asyncio.create_task(self.simulate_charging_session())
                    last_charging_session = current_time
                
                await asyncio.sleep(5)  # Check every 5 seconds
                
        except Exception as e:
            print(f"❌ Simulation error: {e}")
        finally:
            print("🛑 Simulation stopped")
            if self.websocket:
                await self.websocket.close()
    
    def stop(self):
        """Stop the simulation"""
        self.running = False

def main():
    """Main entry point"""
    print("🔋 Aelyx EV Charging Data Simulator")
    print("=" * 50)
    
    simulator = AelyxDataSimulator()
    
    try:
        # Run the simulation
        asyncio.run(simulator.run_continuous_simulation())
    except KeyboardInterrupt:
        print("\n🛑 Simulation stopped by user")
    except Exception as e:
        print(f"❌ Unexpected error: {e}")

if __name__ == "__main__":
    main()