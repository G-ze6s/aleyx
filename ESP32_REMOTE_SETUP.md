# ESP32 Implementation Guide for Aelyx Backend (REMOTE ACCESS)

Since the ESP32 is in another location (state/country), it cannot connect to your local `192.168.x.x` address. You must expose your local backend to the internet.

We will use **Ngrok** (a secure tunneling service) to give your laptop a public URL.

## 1. Setup Ngrok (On Your Laptop)
1. Download ngrok from [ngrok.com](https://ngrok.com/download)
2. Run this command in a new terminal:
   ```bash
   ngrok http 8000
   ```
3. Copy the **Forwarding URL** it gives you (e.g., `https://a1b2-c3d4.ngrok-free.app`).

## 2. ESP32 Configuration
Update the ESP32 code to use this **Public URL** instead of the local IP.

**Endpoint:** `https://proterandrous-endocarditic-shane.ngrok-free.dev/charging`

**New API Key Header:**
Header: `x-api-key: EV_SECRET_123`

## 3. JSON Data Format
Send the following JSON payload every 1-2 seconds loop.

### While Charging
```json
{
  "device_id": "ESP32_REAL_001",
  "voltage": 230.45,       // Float (Volts)
  "current": 16.10,        // Float (Amps)
  "power_kw": 3.71,        // Float (kW = V*A/1000)
  "energy_kwh": 0.05,      // Float (Accumulated kWh)
  "status": "charging"     // String (LOWERCASE)
}
```

### When Completed
Send this ONCE when the user unplugs or session ends.
```json
{
  "device_id": "ESP32_REAL_001",
  "voltage": 0.0,
  "current": 0.0,
  "power_kw": 0.0,
  "energy_kwh": 1.25,      // Final total energy
  "status": "completed"
}
```

### Idle State
(Optional) Send this when waiting for a car.
```json
{
  "device_id": "ESP32_REAL_001",
  "voltage": 230.0,
  "current": 0.0,
  "power_kw": 0.0,
  "energy_kwh": 0.0,
  "status": "idle"
}
```
