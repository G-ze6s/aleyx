
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';

class BackendService extends ChangeNotifier {
  // IMPORTANT: On a physical Android device, use your PC's local IP address (detected below)
  // On an emulator, use 10.0.2.2:8000
  static const String _baseUrl = 'http://10.195.83.139:8001'; // Wi-Fi LAN IP

  // This must match the API_KEY in your backend .env file
  static const String _apiKey = 'EV_SECRET_123'; 

  bool _isLoading = false;
  String? _error;

  bool get isLoading => _isLoading;
  String? get error => _error;

  String? currentUser;
  String? currentWalletAddress;

  Future<String?> relayPayment({
    required String recipientAddress,
    required double amount,
  }) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final url = Uri.parse('$_baseUrl/relay-payment');
      
      debugPrint('🚀 [Backend] Sending payment request to $url');
      debugPrint('   Recipeint: $recipientAddress');
      debugPrint('   Amount: $amount');

      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': _apiKey,
        },
        body: jsonEncode({
          'recipient_address': recipientAddress,
          'amount_pol': amount,
          'device_id': 'MOBILE_APP_NFC',
        }),
      );

      debugPrint('Response status: ${response.statusCode}');
      debugPrint('Response body: ${response.body}');

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _isLoading = false;
        notifyListeners();
        return data['tx_hash'];
      } else {
        throw Exception('Server Error: ${response.body}');
      }
    } catch (e) {
      _error = e.toString();
      _isLoading = false;
      notifyListeners();
      return null;
    }
  }

  Future<bool> registerUser({
    required String fullName,
    required String email,
    required String evModel,
    required String walletAddress,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/register'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': _apiKey,
        },
        body: jsonEncode({
          'full_name': fullName,
          'email': email,
          'ev_model': evModel,
          'wallet_address': walletAddress,
        }),
      );

      if (response.statusCode == 200) {
        currentUser = fullName;
        currentWalletAddress = walletAddress;
        notifyListeners();
        return true;
      } else {
        debugPrint('Registration Error: ${response.body}');
        return false;
      }
    } catch (e) {
      debugPrint('Registration Exception: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>?> getDashboardStats() async {
    try {
      debugPrint('🔄 Fetching dashboard from $_baseUrl/dashboard-stats ...');
      final response = await http.get(
        Uri.parse('$_baseUrl/dashboard-stats'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': _apiKey,
        },
      );
      debugPrint('📡 dashboard-stats status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        debugPrint('✅ Dashboard balance: ${data['balance']}');
        return {
          'balance': data['balance']?.toString() ?? '0.0000 POL',
          'soc': data['soc']?.toString() ?? '0%',
          'range': data['range']?.toString() ?? '0 km',
          'health': data['health']?.toString() ?? '0% SOH',
          'co2': data['co2']?.toString() ?? '0 tons',
          'time': data['time']?.toString() ?? '-- min',
          'status': data['status']?.toString() ?? 'Ready',
          'cost': data['cost']?.toString() ?? '0.0 POL',
          'power_kw': data['power_kw']?.toString() ?? '0.0',
          'current': data['current']?.toString() ?? '0.0',
          'voltage': data['voltage']?.toString() ?? '0.0',
          'energy_kwh': data['energy_kwh']?.toString() ?? '0.0',
          'elapsed': data['elapsed']?.toString() ?? '00:00:00',
          'remaining': data['remaining']?.toString() ?? '--',
          'range_added': data['range_added']?.toString() ?? '0',
          'tx_hash': data['tx_hash']?.toString() ?? '',
          'recipient': data['recipient']?.toString() ?? '',
          // ============== MICRO-BILLING DATA ==============
          'available_minutes': data['available_minutes'] ?? 0.0,
          'available_seconds': data['available_seconds'] ?? 0,
          'remaining_time': data['remaining_time']?.toString() ?? '--',
          'rate_per_minute': data['rate_per_minute'] ?? 0.05,
          'billing_active': data['billing_active'] ?? false,
          'billing_session_id': data['billing_session_id'],
          'current_balance': data['current_balance'] ?? 0.0,
          'consumed_amount': data['consumed_amount'] ?? 0.0,
          'remaining_seconds': data['remaining_seconds'] ?? 0,
          'remaining_formatted': data['remaining_formatted'] ?? '--',
          // ============== WALLET BALANCE DATA ==============
          'wallet_balance': data['wallet_balance'] ?? 0.0,  // Real blockchain POL
          'app_balance': data['app_balance'] ?? 0.0,  // In-app balance (for charging)
          // =================================================
        };
      }
    } catch (e) {
      debugPrint('Warning: Could not fetch dashboard stats: $e');
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> getTransactions() async {
    try {
      debugPrint('🔄 Fetching transactions from $_baseUrl/transactions ...');
      final response = await http.get(
        Uri.parse('$_baseUrl/transactions'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': _apiKey,
        },
      ).timeout(const Duration(seconds: 10));
      debugPrint('📡 transactions status: ${response.statusCode}');
      if (response.statusCode == 200) {
        final list = List<Map<String, dynamic>>.from(jsonDecode(response.body));
        debugPrint('✅ Got ${list.length} transactions');
        return list;
      }
    } catch (e) {
      debugPrint('❌ Error fetching transactions: $e');
    }
    return [];
  }

  /// Get live charging data (latest Arduino session from DB)
  Future<Map<String, dynamic>?> getLiveCharging() async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/live-charging'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': _apiKey,
        },
      );
      if (response.statusCode == 200) {
        return Map<String, dynamic>.from(jsonDecode(response.body));
      }
    } catch (e) {
      debugPrint('Error fetching live charging: $e');
    }
    return null;
  }

  // ==========================================================================
  // MICRO-BILLING API
  // Time-based billing: 0.05 POL per minute
  // ==========================================================================

  /// Start a micro-billing session
  /// Locks entire wallet balance and starts per-second deduction
  Future<Map<String, dynamic>?> startBilling({
    required String deviceId,
    String? recipientAddress,
  }) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final url = Uri.parse('$_baseUrl/billing/start');
      debugPrint('💰 [Billing] Starting session for device: $deviceId');

      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': _apiKey,
        },
        body: jsonEncode({
          'device_id': deviceId,
          'user_id': 'default_user',
          if (recipientAddress != null) 'recipient_address': recipientAddress,
        }),
      );

      debugPrint('📡 billing/start status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _isLoading = false;
        notifyListeners();
        
        if (data['success'] == true) {
          debugPrint('✅ Billing started: ${data['session_id']} | Available: ${data['available_minutes']} min');
          return Map<String, dynamic>.from(data);
        } else {
          _error = data['error'] ?? 'Failed to start billing';
          return null;
        }
      } else {
        throw Exception('Billing start failed: ${response.body}');
      }
    } catch (e) {
      _error = e.toString();
      _isLoading = false;
      notifyListeners();
      debugPrint('❌ Billing start error: $e');
      return null;
    }
  }

  /// Stop a micro-billing session
  /// Calculates final settlement and sends blockchain transaction
  Future<Map<String, dynamic>?> stopBilling({
    required String sessionId,
    String reason = 'User requested',
  }) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final url = Uri.parse('$_baseUrl/billing/stop');
      debugPrint('⏹️ [Billing] Stopping session: $sessionId');

      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': _apiKey,
        },
        body: jsonEncode({
          'session_id': sessionId,
          'reason': reason,
        }),
      );

      debugPrint('📡 billing/stop status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _isLoading = false;
        notifyListeners();
        
        if (data['success'] == true) {
          debugPrint('✅ Billing stopped | Consumed: ${data['consumed_amount']} POL | Refund: ${data['refund_amount']} POL');
          return Map<String, dynamic>.from(data);
        } else {
          _error = data['error'] ?? 'Failed to stop billing';
          return null;
        }
      } else {
        throw Exception('Billing stop failed: ${response.body}');
      }
    } catch (e) {
      _error = e.toString();
      _isLoading = false;
      notifyListeners();
      debugPrint('❌ Billing stop error: $e');
      return null;
    }
  }

  /// Get current billing session status
  Future<Map<String, dynamic>?> getBillingStatus(String sessionId) async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/billing/status/$sessionId'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': _apiKey,
        },
      );

      if (response.statusCode == 200) {
        return Map<String, dynamic>.from(jsonDecode(response.body));
      }
    } catch (e) {
      debugPrint('Error fetching billing status: $e');
    }
    return null;
  }

  /// Estimate available charging time based on balance
  Future<Map<String, dynamic>?> estimateChargingTime({double? balance}) async {
    try {
      final uri = balance != null
          ? Uri.parse('$_baseUrl/billing/estimate?balance=$balance')
          : Uri.parse('$_baseUrl/billing/estimate');

      final response = await http.get(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': _apiKey,
        },
      );

      if (response.statusCode == 200) {
        return Map<String, dynamic>.from(jsonDecode(response.body));
      }
    } catch (e) {
      debugPrint('Error estimating charging time: $e');
    }
    return null;
  }

  // ==========================================================================
  // TOP-UP API
  // Transfer POL from real wallet to in-app balance for charging
  // ==========================================================================

  /// Top-up in-app balance from real wallet
  /// This transfers POL to the station wallet and credits app balance
  Future<Map<String, dynamic>?> topUpBalance({
    required double amount,
    String userId = 'default_user',
  }) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final url = Uri.parse('$_baseUrl/topup/pol');
      debugPrint('💰 [TopUp] Transferring $amount POL to app balance...');

      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': _apiKey,
        },
        body: jsonEncode({
          'amount': amount,
          'user_id': userId,
        }),
      );

      debugPrint('📡 topup/pol status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _isLoading = false;
        notifyListeners();
        
        if (data['success'] == true) {
          debugPrint('✅ Top-up successful: +${data['amount_topped_up']} POL | New balance: ${data['new_app_balance']} POL');
          return Map<String, dynamic>.from(data);
        } else {
          _error = data['error'] ?? 'Top-up failed';
          return data;  // Return data even on failure for error handling
        }
      } else {
        throw Exception('Top-up failed: ${response.body}');
      }
    } catch (e) {
      _error = e.toString();
      _isLoading = false;
      notifyListeners();
      debugPrint('❌ Top-up error: $e');
      return null;
    }
  }

  /// Get current in-app balance
  Future<Map<String, dynamic>?> getAppBalance({
    String userId = 'default_user',
  }) async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/topup/balance?user_id=$userId'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': _apiKey,
        },
      );

      if (response.statusCode == 200) {
        return Map<String, dynamic>.from(jsonDecode(response.body));
      }
    } catch (e) {
      debugPrint('Error fetching app balance: $e');
    }
    return null;
  }

  /// Get top-up history
  Future<List<Map<String, dynamic>>> getTopUpHistory({
    String userId = 'default_user',
  }) async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/topup/history?user_id=$userId'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': _apiKey,
        },
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return List<Map<String, dynamic>>.from(data['history'] ?? []);
      }
    } catch (e) {
      debugPrint('Error fetching top-up history: $e');
    }
    return [];
  }
}

