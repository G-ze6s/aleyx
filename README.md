# 🔋 Aelyx EV Charging App

A premium, modern Flutter application for Electric Vehicle charging with **real-time WebSocket integration** and blockchain-powered wallet functionality.

![Aelyx Wallet Interface](assets/images/wallet-preview.png)

## ✨ Key Features

### 🏠 **Advanced Wallet System**
- **Real-time balance tracking** via FastAPI WebSocket
- **Multi-token support** (AVAX, MATIC, ETH)
- **External wallet integration** (MetaMask, Trust, Coinbase)
- **Credit/Debit card support** (Visa, Mastercard, Apple Pay)

### 📊 **Live Transaction History** 
- **Blockchain session tracking** with real transaction IDs
- **Real-time charging cost calculation** (AVAX tokens)
- **Station-specific transaction history**
- **Explorer link integration** for transaction verification

### 🗺️ **Smart Station Management**
- **Live station status** via WebSocket
- **Real-time availability updates**
- **Dynamic pricing based on network load**
- **Interactive map with live data**

### ⚡ **Real-time Charging Sessions**
- **WebSocket-powered live updates**
- **Real energy consumption tracking** (kWh)
- **Live duration monitoring**
- **Dynamic cost calculation**

## 🛠️ Tech Stack

### **Frontend**
- **Flutter 3.7.2+** - Cross-platform UI
- **GoRouter** - Declarative navigation
- **WebSocket** - Real-time data streaming
- **NFC Manager** - Contactless payments
- **Google Fonts** - Custom typography (Inter)

### **Backend**
- **FastAPI** - High-performance Python API
- **WebSocket** - Real-time communication
- **SQLAlchemy** - Database ORM
- **Web3.py** - Blockchain integration
- **PostgreSQL** - Production database

### **Blockchain Integration**
- **Polygon Network** - Fast, low-cost transactions
- **AVAX Token** - Primary payment token
- **Smart Contract** - Automated charging payments
- **Real Transaction IDs** - Blockchain verification

## 🏗️ Project Architecture

```
aelyx_ev_charging/
├── lib/
│   ├── core/
│   │   ├── router/          # Navigation & routing
│   │   ├── theme/           # Dark mode theming
│   │   └── utils/           # Utility functions
│   ├── features/
│   │   ├── home/            # Dashboard & overview
│   │   ├── wallet/          # Balance & transactions
│   │   ├── map/             # Station discovery
│   │   ├── history/         # Transaction history
│   │   └── profile/         # User management
│   ├── services/
│   │   ├── websocket_service.dart    # Real-time data
│   │   ├── wallet_service.dart       # Balance management
│   │   └── api_service.dart          # HTTP requests
│   └── pages/
│       ├── wallet_page.dart          # Wallet interface
│       └── charging_page_websocket.dart # Live charging
├── backend/
│   ├── main.py              # FastAPI WebSocket server
│   ├── simulator.py         # Mock data generator
│   └── requirements.txt     # Python dependencies
└── test/
    ├── test_websocket.py     # WebSocket tests
    └── test_backend.py       # API tests
```

## 🚀 Quick Start

### **Prerequisites**
```bash
# Flutter SDK 3.7.2+
flutter --version

# Python 3.8+
python --version

# Node.js (optional, for web)
node --version
```

### **Backend Setup**
```bash
cd backend/
python -m venv venv
source venv/bin/activate  # On Windows: venv\Scripts\activate
pip install -r requirements.txt
python main.py
```

### **Frontend Setup**
```bash
flutter pub get
flutter run
```

## � ESP32 Charging Simulation

### **Real-Time Charging System**
The platform includes a production-grade ESP32 simulator for testing real-time charging:

**Quick Start:**
```bash
# Terminal 1: Start backend
cd backend
python main.py

# Terminal 2: Run ESP32 simulator (2-minute session)
python simulate.py
```

**Features:**
- ✅ **Realistic physics**: Voltage fluctuations, current ramping, power calculations
- ✅ **Live updates**: Sends data every 2 seconds via HTTP POST
- ✅ **WebSocket streaming**: Real-time dashboard updates
- ✅ **Blockchain integration**: Automatic payment at session end
- ✅ **No DB writes during charging**: In-memory accumulation only

**Custom Session:**
```bash
python simulate.py --duration 300 --current 32.0 --voltage 230.0
```

**Testing:**
```bash
# Run integration test suite
python test_esp32_integration.py
```

📖 **Full Documentation:** See [ESP32_IMPLEMENTATION.md](ESP32_IMPLEMENTATION.md) for complete architecture, API endpoints, and troubleshooting.

## �📱 UI Screens

### 🏦 **Wallet Screen**
- **Balance Display**: Real-time AVAX balance from FastAPI
- **Top-up Interface**: Quick amount selection (+5, +10, +20, +50)
- **Payment Methods**: External wallets + traditional cards
- **Live Updates**: WebSocket balance synchronization

### 📈 **Transaction History**
- **Real Blockchain Data**: Actual transaction IDs from Polygon
- **Station Details**: Alpha-7, Neon Plaza, Zenith Sector stations
- **Live Status**: CONFIRMED, FINALIZED transaction states
- **Cost Tracking**: Real AVAX token costs per session

### ⚡ **Live Charging Interface**
- **Real-time Metrics**: Live kWh consumption
- **Duration Tracking**: Actual session time
- **Cost Calculator**: Real-time AVAX cost updates
- **WebSocket Data**: Live station status updates

## 🔌 WebSocket Integration

### **Real-time Features**
- **Balance Updates**: Live wallet balance changes
- **Station Status**: Real-time availability
- **Charging Sessions**: Live progress tracking
- **Transaction Notifications**: Instant blockchain confirmations

### **API Endpoints**
```
WebSocket: ws://localhost:8000/ws
REST API: http://localhost:8000/api/
├── /balance           # Get user balance
├── /stations          # Station data
├── /transactions      # Transaction history
└── /charging/status   # Live charging data
```

## 🧪 Testing & Simulation

### **Data Simulation**
```bash
# Run mock data generator
python simulator.py

# Test WebSocket connection
python test_websocket.py

# Full backend testing
python test_backend_complete.py
```

### **Sample Data**
- **Mock Stations**: Alpha-7, Neon Plaza, Zenith Sector
- **Real Blockchain IDs**: Actual Polygon transaction hashes
- **Live Pricing**: Dynamic AVAX costs
- **Session Simulation**: Real charging scenarios

## 🎨 Design System

- **Color Scheme**: Deep blacks with teal accents
- **Typography**: Inter font family
- **UI Elements**: Glassmorphism cards with subtle borders
- **Animations**: Smooth transitions and micro-interactions
- **Icons**: Custom EV charging iconography

## 📦 Dependencies

### **Flutter**
```yaml
dependencies:
  flutter: sdk: flutter
  go_router: ^13.0.0
  google_fonts: ^6.0.0
  websocket_client: ^0.2.0
  http: ^1.0.0
  provider: ^6.0.0
```

### **Python**
```txt
fastapi==0.104.0
uvicorn==0.24.0
websockets==12.0
sqlalchemy==2.0.0
web3==6.0.0
```

## 🔧 Configuration

### **Environment Variables**
```env
# Backend (.env)
DATABASE_URL=postgresql://user:pass@localhost/aelyx
POLYGON_RPC_URL=https://polygon-rpc.com
WALLET_PRIVATE_KEY=your_private_key
```

### **Flutter Configuration**
```dart
// lib/core/config.dart
class AppConfig {
  static const String apiBaseUrl = 'http://localhost:8000';
  static const String wsUrl = 'ws://localhost:8000/ws';
}
```

## 🌟 Live Features Showcase

✅ **Real Balance Updates** - FastAPI WebSocket integration  
✅ **Blockchain Transactions** - Actual Polygon network TXs  
✅ **Live Station Data** - Real-time availability & pricing  
✅ **WebSocket Streaming** - No more mock data  
✅ **Dynamic UI Updates** - Live balance & status changes  
✅ **Transaction History** - Real blockchain explorer links  

---

**🔋 Aelyx - Powering the Future of EV Charging**

*Built with Flutter 💙 • Powered by FastAPI ⚡ • Secured by Blockchain 🔐*

1. Ensure Flutter matches the version in `pubspec.yaml` (SDK >= 3.7.2).
2. Run `flutter pub get`.
3. Run `flutter run`.

## Design Notes

- **Color Palette**: Electric Green (#00E676) and Deep Black (#121212) create a high-contrast, energy-focused look.
- **Typography**: "Inter" font for clean readability.
- **Interaction**: Bottom sheets and hero animations for a fluid experience.
