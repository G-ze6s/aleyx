/// WebSocket Integration Provider for Existing Pages
/// 
/// Integrates with existing Aelyx app structure without changing UI/theme
/// Provides WebSocket functionality to home_screen, wallet_screen, etc.
library;

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'websocket_service.dart';

class WebSocketProvider extends ChangeNotifier {
  late ChargingWebSocketService wsService;
  
  // Connection state
  bool _isConnected = false;
  String _connectionStatus = 'Disconnected';
  
  // Current session
  Map<String, dynamic>? _currentSession;
  final List<Map<String, dynamic>> _sessionHistory = [];
  
  // Real-time data
  double _voltage = 0.0;
  double _current = 0.0;
  double _powerKw = 0.0;
  double _energyKwh = 0.0;
  double _soc = 0.0;
  
  // Payment state
  String? _lastTxHash;
  int? _lastBlockNumber;
  int _totalTransactions = 0;
  double _totalEnergyDelivered = 0.0;
  double _totalEarnings = 0.0;
  
  // Getters
  bool get isConnected => _isConnected;
  String get connectionStatus => _connectionStatus;
  Map<String, dynamic>? get currentSession => _currentSession;
  List<Map<String, dynamic>> get sessionHistory => _sessionHistory;
  
  double get voltage => _voltage;
  double get current => _current;
  double get powerKw => _powerKw;
  double get energyKwh => _energyKwh;
  double get soc => _soc;
  
  String? get lastTxHash => _lastTxHash;
  int? get lastBlockNumber => _lastBlockNumber;
  int get totalTransactions => _totalTransactions;
  double get totalEnergyDelivered => _totalEnergyDelivered;
  double get totalEarnings => _totalEarnings;

  WebSocketProvider({String? backendUrl}) {
    wsService = ChargingWebSocketService(
      backendUrl: backendUrl ?? 'ws://10.195.83.139:8001/ws/charging',
    );
  }

  /// Connect to WebSocket backend
  Future<void> connect() async {
    try {
      await wsService.connect();
      _isConnected = true;
      _connectionStatus = '✅ Connected';
      _listenForUpdates();
      notifyListeners();
    } catch (e) {
      _isConnected = false;
      _connectionStatus = '❌ Failed: $e';
      notifyListeners();
      rethrow;
    }
  }

  /// Disconnect from WebSocket
  void disconnect() {
    wsService.disconnect();
    _isConnected = false;
    _connectionStatus = 'Disconnected';
    notifyListeners();
  }

  /// Send real charging data (from charger or simulator)
  Future<void> startCharging({
    required String deviceId,
    required double voltage,
    required double current,
    required double powerKw,
    required double energyKwh,
    required double soc,
    required double price,
    String status = 'charging',
  }) async {
    try {
      _currentSession = {
        'device_id': deviceId,
        'start_time': DateTime.now(),
        'status': status,
      };

      final response = await wsService.sendChargingData(
        deviceId: deviceId,
        voltage: voltage,
        current: current,
        powerKw: powerKw,
        energyKwh: energyKwh,
        soc: soc,
        price: price,
        status: status,
      );

      // Update session with response
      if (response['type'] == 'payment_confirmed') {
        _lastTxHash = response['tx_hash'];
        _lastBlockNumber = response['block_number'];
        _totalTransactions++;
        _totalEnergyDelivered += energyKwh;
        _totalEarnings += (energyKwh * price);

        _currentSession!['tx_hash'] = _lastTxHash;
        _currentSession!['confirmed'] = true;

        _sessionHistory.insert(0, _currentSession!);
        if (_sessionHistory.length > 50) _sessionHistory.removeLast();
      }

      notifyListeners();
    } catch (e) {
      print('❌ Error starting charging: $e');
      rethrow;
    }
  }

  /// Stream real-time sensor data to backend
  Future<void> streamSensorData({
    required String deviceId,
    required Stream<Map<String, dynamic>> sensorDataStream,
    required double pricePerKwh,
  }) async {
    try {
      await for (var sensorData in sensorDataStream) {
        if (!_isConnected) break;

        // Update UI state
        _voltage = sensorData['voltage'] ?? 0.0;
        _current = sensorData['current'] ?? 0.0;
        _powerKw = sensorData['power_kw'] ?? 0.0;
        _energyKwh = sensorData['energy_kwh'] ?? 0.0;
        _soc = sensorData['soc'] ?? 0.0;

        // Send to backend
        final response = await wsService.sendChargingData(
          deviceId: deviceId,
          voltage: _voltage,
          current: _current,
          powerKw: _powerKw,
          energyKwh: _energyKwh,
          soc: _soc,
          price: pricePerKwh,
          status: 'charging',
        );

        if (response['type'] == 'payment_confirmed') {
          _lastTxHash = response['tx_hash'];
          _lastBlockNumber = response['block_number'];
          _totalTransactions++;
        }

        notifyListeners();
      }
    } catch (e) {
      print('❌ Error streaming sensor data: $e');
    }
  }

  /// Listen for real-time updates from backend
  void _listenForUpdates() {
    wsService.listen().listen((update) {
      switch (update['type']) {
        case 'payment_confirmed':
          _handlePaymentConfirmed(update);
          break;
        case 'charging_update':
          _handleChargingUpdate(update);
          break;
        case 'error':
          _handleError(update);
          break;
      }
      notifyListeners();
    });
  }

  void _handlePaymentConfirmed(Map<String, dynamic> data) {
    _lastTxHash = data['tx_hash'];
    _lastBlockNumber = data['block_number'];
    _totalTransactions++;
    _totalEnergyDelivered += (_energyKwh);
    _totalEarnings += (data['payment_pol'] ?? 0.0001);

    print('✅ Payment Confirmed: ${data['tx_hash']}');
  }

  void _handleChargingUpdate(Map<String, dynamic> data) {
    print('📡 Update: ${data['device_id']}');
  }

  void _handleError(Map<String, dynamic> data) {
    _connectionStatus = '❌ Error: ${data['message']}';
    print('❌ WebSocket Error: ${data['message']}');
  }

  /// Get session statistics
  Map<String, dynamic> getStats() {
    return {
      'total_transactions': _totalTransactions,
      'total_energy': _totalEnergyDelivered,
      'total_earnings': _totalEarnings,
      'last_tx_hash': _lastTxHash,
      'sessions_count': _sessionHistory.length,
    };
  }

  /// Clear all data
  void clearData() {
    _currentSession = null;
    _sessionHistory.clear();
    _totalTransactions = 0;
    _totalEnergyDelivered = 0.0;
    _totalEarnings = 0.0;
    _lastTxHash = null;
    _lastBlockNumber = null;
    notifyListeners();
  }

  @override
  void dispose() {
    disconnect();
    super.dispose();
  }
}
