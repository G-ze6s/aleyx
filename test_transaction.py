#!/usr/bin/env python3
"""
Test script for EV charging API with Polygon Amoy transaction
"""
import requests
import json
import time

# API endpoint
API_URL = "http://127.0.0.1:8001/charging"
API_KEY = "EV_SECRET_123"

# Mock charging data
charging_data = {
    "device_id": "EV_TEST_001",
    "voltage": 230.0,
    "current": 12.5,
    "power_kw": 2.8,
    "energy_kwh": 0.2,
    "soc": 60.0,
    "price": 5.0,
    "status": "charging"
}

print("\n" + "="*70)
print("🧪 EV CHARGING API TEST - POLYGON AMOY TRANSACTION")
print("="*70)

print(f"\n📡 API Endpoint: {API_URL}")
print(f"🔑 API Key: {API_KEY}")
print(f"\n📤 Sending charging data:")
print(json.dumps(charging_data, indent=2))

try:
    print("\n⏳ Waiting for transaction...\n")
    
    response = requests.post(
        API_URL,
        json=charging_data,
        headers={
            "x-api-key": API_KEY,
            "Content-Type": "application/json"
        },
        timeout=30
    )
    
    print(f"✅ Response Status Code: {response.status_code}")
    print(f"   Status: {'SUCCESS' if response.status_code == 200 else 'ERROR'}")
    
    print(f"\n📄 Response Body:")
    response_json = response.json()
    print(json.dumps(response_json, indent=2))
    
    if response.status_code == 200:
        print("\n" + "="*70)
        print("✅ TRANSACTION SUCCESSFUL!")
        print("="*70)
        
        if "tx_hash" in response_json:
            tx_hash = response_json["tx_hash"]
            explorer_url = f"https://amoy.polygonscan.com/tx/{tx_hash}"
            print(f"\n🔗 Transaction Hash: {tx_hash}")
            print(f"🔍 View on Amoy Scan: {explorer_url}")
        
        if "payment_pol" in response_json:
            print(f"💰 Payment Amount: {response_json['payment_pol']} POL")
        
        print(f"📊 Message: {response_json.get('message', 'N/A')}")
        print(f"📱 Device ID: {response_json.get('device_id', 'N/A')}")
        
    else:
        print(f"\n❌ ERROR: {response.text}")
        
except requests.exceptions.ConnectionError as e:
    print(f"\n❌ Connection Error: Could not connect to API")
    print(f"   Make sure the server is running on {API_URL}")
    print(f"   Error: {str(e)}")
    
except requests.exceptions.Timeout:
    print(f"\n❌ Timeout: Request took too long")
    print(f"   The transaction might still be processing...")
    
except Exception as e:
    print(f"\n❌ Error: {str(e)}")

print("\n" + "="*70 + "\n")
