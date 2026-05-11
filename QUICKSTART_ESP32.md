# ESP32 Charging System - Quick Reference

## 🚀 Start Everything

```bash
# Start backend
cd backend && python main.py

# Start ESP32 simulator (new terminal)
python simulate.py

# Start Flutter app (new terminal)
flutter run
```

## 📡 Key Endpoints

| Endpoint | Method | Purpose |
|----------|--------|---------|
| `/charging` | POST | Receive ESP32 data |
| `/ws/charging` | WebSocket | Real-time streaming |
| `/live-charging` | GET | Current charging status |
| `/dashboard-stats` | GET | Dashboard data |
| `/session/start` | POST | Start physics session |
| `/session/stop` | POST | Stop session + blockchain |

## 🔧 Simulator Options

```bash
# Basic (2 minutes)
python simulate.py

# Custom duration
python simulate.py --duration 300

# Full options
python simulate.py \
  --device ESP32_001 \
  --backend http://192.168.1.100:8000 \
  --duration 120 \
  --interval 2.0 \
  --current 32.0 \
  --voltage 230.0 \
  --recipient 0xYourAddress
```

## 🧪 Quick Test

```bash
# Run all tests
python test_esp32_integration.py

# Manual test
curl -X POST http://localhost:8000/charging \
  -H "x-api-key: EV_SECRET_123" \
  -H "Content-Type: application/json" \
  -d '{
    "device_id": "TEST001",
    "voltage": 230.0,
    "current": 16.0,
    "power_kw": 3.68,
    "energy_kwh": 0.0,
    "soc": 45.0,
    "status": "charging"
  }'
```

## 📊 Data Flow

```
ESP32 → POST /charging → Backend Memory → WebSocket → Flutter UI
                              ↓
                      (status=completed)
                              ↓
                    Blockchain Transaction
                              ↓
                        Database Save
                              ↓
                   WebSocket Completion Event
```

## 🐛 Troubleshooting

| Issue | Solution |
|-------|----------|
| Backend won't start | Check `.env` file, database will auto-fallback to SQLite |
| Simulator can't connect | Verify backend is running on port 8000 |
| No WebSocket updates | Check Flutter WebSocket URL matches backend IP |
| Transaction pending | Verify wallet has POL for gas fees |

## 🔑 Environment Variables

```bash
# backend/.env
DATABASE_URL=postgresql://user:pass@host/db
API_KEY=EV_SECRET_123
PRIVATE_KEY=your_polygon_private_key
POLYGON_RPC=https://rpc-amoy.polygon.technology
```

## 📱 Flutter WebSocket

Already implemented in:
- `lib/pages/charging_page_websocket.dart`
- `lib/services/websocket_service.dart`

Connection string:
```dart
ws://YOUR_BACKEND_IP:8000/ws/charging
```

## ⚡ Performance

- **Update Interval**: 2 seconds
- **WebSocket Latency**: < 50ms
- **DB Writes**: 1 per session (final only)
- **Blockchain**: 3-5 seconds per transaction

## 🎯 Architecture Rules

✅ **DO:**
- Stream live data via WebSocket
- Keep charging data in memory
- Write to DB only on completion
- Send blockchain TX at session end

❌ **DON'T:**
- Write to DB during active charging
- Send multiple blockchain TXs per session
- Store temporary data in database

## 📖 Full Docs

See [ESP32_IMPLEMENTATION.md](ESP32_IMPLEMENTATION.md) for complete details.
