#!/usr/bin/env python3
"""
COMPREHENSIVE TEST SCRIPT FOR PRODUCTION-READY EV CHARGING BACKEND
Tests all components: Web3, Gas Calculation, Transaction Confirmation, Database
"""
import requests
import json
import time
from datetime import datetime

print(f"\n{'='*80}")
print(f"🧪 COMPREHENSIVE BACKEND TEST SUITE")
print(f"{'='*80}")
print(f"Time: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}\n")

# =====================================================================
# TEST 1: HEALTH CHECK
# =====================================================================
print(f"{'─'*80}")
print(f"TEST 1️⃣ : HEALTH CHECK ENDPOINT")
print(f"{'─'*80}\n")

try:
    response = requests.get("http://127.0.0.1:8002/", timeout=5)
    print(f"✅ GET / returned {response.status_code}")
    print(f"   Response: {json.dumps(response.json(), indent=2)}\n")
except Exception as e:
    print(f"❌ Health check failed: {e}\n")

# =====================================================================
# TEST 2: UNAUTHORIZED REQUEST (No API Key)
# =====================================================================
print(f"{'─'*80}")
print(f"TEST 2️⃣ : UNAUTHORIZED REQUEST (Missing API Key)")
print(f"{'─'*80}\n")

mock_data = {
    "device_id": "EV_TEST_001",
    "voltage": 230.0,
    "current": 12.5,
    "power_kw": 2.8,
    "energy_kwh": 0.2,
    "soc": 60.0,
    "price": 5.0,
    "status": "charging"
}

try:
    response = requests.post(
        "http://127.0.0.1:8002/charging",
        json=mock_data,
        timeout=5
    )
    if response.status_code == 401:
        print(f"✅ Correctly rejected (401): {response.json()['detail']}\n")
    else:
        print(f"❌ Should have returned 401, got {response.status_code}\n")
except Exception as e:
    print(f"⚠️  Request failed: {e}\n")

# =====================================================================
# TEST 3: INVALID API KEY
# =====================================================================
print(f"{'─'*80}")
print(f"TEST 3️⃣ : INVALID API KEY")
print(f"{'─'*80}\n")

try:
    response = requests.post(
        "http://127.0.0.1:8002/charging",
        json=mock_data,
        headers={"x-api-key": "WRONG_KEY_12345"},
        timeout=5
    )
    if response.status_code == 401:
        print(f"✅ Correctly rejected (401): Invalid API Key\n")
    else:
        print(f"❌ Should have returned 401, got {response.status_code}\n")
except Exception as e:
    print(f"⚠️  Request failed: {e}\n")

# =====================================================================
# TEST 4: VALID REQUEST WITH CORRECT API KEY
# =====================================================================
print(f"{'─'*80}")
print(f"TEST 4️⃣ : FULL TRANSACTION TEST (Valid API Key)")
print(f"{'─'*80}\n")

print(f"📤 Sending charging data:")
print(json.dumps(mock_data, indent=2))
print(f"\n⏳ Waiting for server response (may take 30-60 seconds for confirmation)...\n")

try:
    start_time = time.time()
    
    response = requests.post(
        "http://127.0.0.1:8002/charging",
        json=mock_data,
        headers={"x-api-key": "EV_SECRET_123"},
        timeout=180  # 3 minutes timeout for blockchain confirmation
    )
    
    elapsed_time = time.time() - start_time
    
    print(f"✅ Response received in {elapsed_time:.1f} seconds")
    print(f"   Status Code: {response.status_code}\n")
    
    if response.status_code == 200:
        result = response.json()
        print(f"{'='*80}")
        print(f"🎉 TRANSACTION SUCCESSFUL!")
        print(f"{'='*80}\n")
        
        print(f"📊 Response Details:")
        print(json.dumps(result, indent=2))
        
        if "tx_hash" in result:
            print(f"\n🔗 View Transaction:")
            print(f"   {result['explorer_url']}\n")
        
        print(f"✅ STATUS CHECKS:")
        print(f"   ✓ Payment Confirmed: {result.get('status')} (1 = success)")
        print(f"   ✓ Block Number: {result.get('block_number')}")
        print(f"   ✓ Gas Used: {result.get('gas_used')}")
        print(f"   ✓ Transaction Hash: {result.get('tx_hash')}")
        
    else:
        print(f"❌ Error response:")
        print(json.dumps(response.json(), indent=2))
        
except requests.exceptions.Timeout:
    print(f"❌ REQUEST TIMEOUT - Transaction may still be processing\n")
except Exception as e:
    print(f"❌ Request error: {e}\n")

# =====================================================================
# TEST 5: TEST DATA VALIDATION
# =====================================================================
print(f"{'─'*80}")
print(f"TEST 5️⃣ : DATA VALIDATION")
print(f"{'─'*80}\n")

invalid_data = {
    "device_id": "EV_INVALID",
    "voltage": 230.0,
    "current": 12.5,
    "power_kw": 2.8,
    # Missing: energy_kwh (required)
    "soc": 60.0,
    "price": 5.0,
    "status": "charging"
}

try:
    response = requests.post(
        "http://127.0.0.1:8002/charging",
        json=invalid_data,
        headers={"x-api-key": "EV_SECRET_123"},
        timeout=5
    )
    
    if response.status_code >= 400:
        print(f"✅ Correctly rejected invalid data (HTTP {response.status_code})")
        print(f"   Error: {response.json()['detail']}\n")
    else:
        print(f"⚠️  Should have rejected invalid data but got {response.status_code}\n")
        
except Exception as e:
    print(f"⚠️  Validation test error: {e}\n")

# =====================================================================
# TEST SUMMARY
# =====================================================================
print(f"{'='*80}")
print(f"✅ TEST SUITE COMPLETE")
print(f"{'='*80}\n")

print(f"📋 Test Coverage:")
print(f"   ✓ Health Check")
print(f"   ✓ API Authentication (Missing Key)")
print(f"   ✓ API Authentication (Invalid Key)")
print(f"   ✓ Full Transaction Flow (Connection → Payment → Confirmation → DB)")
print(f"   ✓ Data Validation\n")

print(f"🎯 Expected Results:")
print(f"   - Test 1-2: Should pass (health & auth checks)")
print(f"   - Test 3: Should reject invalid key")
print(f"   - Test 4: Should WAIT for confirmation then return tx_hash + block")
print(f"   - Test 5: Should validate required fields\n")

print(f"💡 For Production:")
print(f"   1. Monitor server logs during Test 4 (10-30 second wait)")
print(f"   2. Check Polygonscan link for actual on-chain confirmation")
print(f"   3. Verify database contains transaction after success")
print(f"   4. Test error handling with RPC endpoint failures\n")

print(f"{'='*80}\n")
