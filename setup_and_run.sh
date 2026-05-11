#!/bin/bash

# 🔋 Aelyx EV Charging - Complete Setup & Run Guide
# ================================================

echo "🚀 Starting Aelyx EV Charging System Setup..."
echo ""

# Step 1: Activate Python venv
echo "📦 Step 1: Activating Python Virtual Environment..."
cd backend
source ../venv/Scripts/activate 2>/dev/null || . ../venv/Scripts/activate
echo "✅ Virtual environment activated"
echo ""

# Step 2: Install Python dependencies
echo "📚 Step 2: Installing Python Dependencies..."
pip install -r requirements.txt -q
echo "✅ Dependencies installed"
echo ""

# Step 3: Start FastAPI Backend
echo "⚙️  Step 3: Starting FastAPI Backend Server..."
echo "   Running on: http://localhost:8000"
echo "   WebSocket: ws://localhost:8000/ws"
echo ""
python main.py &
BACKEND_PID=$!
sleep 2
echo "✅ Backend started (PID: $BACKEND_PID)"
echo ""

# Step 4: Start Data Simulator (in background)
echo "🔧 Step 4: Starting Data Simulator..."
echo "   Generating real-time test data..."
python simulator.py &
SIMULATOR_PID=$!
sleep 2
echo "✅ Simulator started (PID: $SIMULATOR_PID)"
echo ""

# Step 5: Run Flutter
echo "📱 Step 5: Building and Running Flutter App..."
cd ..
flutter pub get -q
echo ""
echo "Choose your platform:"
echo "1. Android (requires Android Studio)"
echo "2. iOS (Mac only)"
echo "3. Web (fastest for testing)"
echo ""
read -p "Enter choice [1-3]: " platform_choice

case $platform_choice in
  1)
    echo "🚀 Starting Android Emulator..."
    flutter run -d all
    ;;
  2)
    echo "🚀 Starting iOS Simulator..."
    flutter run -d ios
    ;;
  3)
    echo "🚀 Starting Web App..."
    flutter run -d chrome --web-port=5000
    ;;
  *)
    echo "❌ Invalid choice. Running on default device..."
    flutter run
    ;;
esac

echo ""
echo "✅ Setup Complete!"
echo ""
echo "📊 Dashboard:"
echo "   Backend API: http://localhost:8000"
echo "   WebSocket: ws://localhost:8000/ws"
echo "   API Endpoints:"
echo "     - GET  /api/balance"
echo "     - GET  /api/transactions"
echo "     - GET  /api/stations"
echo "     - POST /api/topup"
echo ""
echo "💡 Tips:"
echo "   - Check backend/main.py for API implementation"
echo "   - Check backend/simulator.py for test data generation"
echo "   - Check lib/services/wallet_service.dart for Flutter integration"
echo ""
echo "🛑 To stop:"
echo "   - Press Ctrl+C in all terminals"
echo "   - Or run: kill $BACKEND_PID $SIMULATOR_PID"
echo ""
