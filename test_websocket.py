#!/usr/bin/env python3
"""
WebSocket client test for real-time EV charging data streaming.
Tests the /ws/charging endpoint with simulated EV charger data.
"""

import asyncio
import json
import websockets
from datetime import datetime


async def test_websocket():
    """Connect to WebSocket and send real charging data"""
    
    uri = "ws://127.0.0.1:8003/ws/charging"
    
    try:
        async with websockets.connect(uri) as websocket:
            print(f"\n{'='*70}")
            print(f"✅ Connected to WebSocket: {uri}")
            print(f"{'='*70}\n")
            
            # Simulate real EV charger data
            charging_data = {
                "type": "charging_data",
                "device_id": "EV_001",
                "voltage": 230.0,
                "current": 12.5,
                "power_kw": 2.88,
                "energy_kwh": 0.5,
                "soc": 75.0,
                "price": 5.0,
                "status": "charging"
            }
            
            print(f"📱 Sending charging data:")
            print(json.dumps(charging_data, indent=2))
            
            # Send charging data to backend
            await websocket.send(json.dumps(charging_data))
            print(f"\n⏳ Waiting for payment confirmation from server...\n")
            
            # Receive payment confirmation
            response = await asyncio.wait_for(websocket.recv(), timeout=15.0)
            response_data = json.loads(response)
            
            print(f"✅ Received confirmation from server:")
            print(json.dumps(response_data, indent=2))
            
            if response_data.get("type") == "payment_confirmed":
                print(f"\n{'='*70}")
                print(f"🎉 PAYMENT SUCCESSFUL!")
                print(f"{'='*70}")
                print(f"  TX Hash: {response_data.get('tx_hash')}")
                print(f"  Block #: {response_data.get('block_number')}")
                print(f"  Gas Used: {response_data.get('gas_used')}")
                print(f"  Amount: {response_data.get('payment_pol')} POL")
                print(f"  Explorer: {response_data.get('explorer_url')}")
                print(f"{'='*70}\n")
            
            # Keep connection alive for a few seconds to see broadcasts
            print(f"📡 Listening for broadcasts for 5 seconds...\n")
            try:
                while True:
                    broadcast = await asyncio.wait_for(websocket.recv(), timeout=5.0)
                    broadcast_data = json.loads(broadcast)
                    print(f"📢 Broadcast received:")
                    print(json.dumps(broadcast_data, indent=2))
            except asyncio.TimeoutError:
                print(f"\n✓ No more messages (timeout reached)")
            
    except Exception as e:
        print(f"\n❌ Error: {str(e)}")
        print(f"\nMake sure the server is running on port 8003 and listening on the LAN interface:")
        print(f"  python -m uvicorn backend.main:app --host 0.0.0.0 --port 8003")        print("  (or if you have cd'd into the backend folder use `python -m uvicorn main:app`)")        print(f"  (or --host 192.168.137.1 if you only want that specific address)")


async def test_ping_pong():
    """Test ping/pong keep-alive mechanism"""
    
    uri = "ws://127.0.0.1:8003/ws/charging"
    
    try:
        async with websockets.connect(uri) as websocket:
            print(f"\n{'='*70}")
            print(f"Testing Ping/Pong Keep-Alive")
            print(f"{'='*70}\n")
            
            # Send ping
            await websocket.send(json.dumps({"type": "ping"}))
            print(f"📤 Sent: ping")
            
            # Receive pong
            response = await asyncio.wait_for(websocket.recv(), timeout=5.0)
            response_data = json.loads(response)
            print(f"📥 Received: {response_data.get('type')}")
            
            print(f"✅ Ping/Pong working!\n")
            
    except Exception as e:
        print(f"❌ Error: {str(e)}\n")


if __name__ == "__main__":
    import sys
    
    print(f"\n🚀 WebSocket Client Test Suite")
    print(f"{'='*70}")
    
    if "--ping" in sys.argv:
        asyncio.run(test_ping_pong())
    else:
        asyncio.run(test_websocket())
