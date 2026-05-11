import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:web3dart/web3dart.dart';

import 'connector.dart';

class Web3Service {
  static const String _defaultAddress = '0xb7df390D78204E346F57F55D7B29ef762BbbA8D7';

  late final Web3Client _client;
  String? _userAddress;
  late EthereumAddress _walletAddress;

  final String rpcUrl = 'https://rpc-amoy.polygon.technology';
  final String backendUrl = 'http://10.195.83.139:8001';

  Web3Service() {
    _client = Web3Client(rpcUrl, http.Client());
    _setAddress(_defaultAddress);
  }

  /// Connect to MetaMask and get user account
  Future<String?> connectMetaMask() async {
    try {
      String? connectedAddress;
      if (kIsWeb) {
        connectedAddress = await connectMetaMaskImpl();
      } else {
        connectedAddress = await _getMetaMaskAccount();
      }

      if (connectedAddress != null) {
        _setAddress(connectedAddress);
        return connectedAddress;
      }
      return null;
    } catch (e) {
      print('Error connecting MetaMask: $e');
      return null;
    }
  }

  /// Get MetaMask account via backend
  Future<String?> _getMetaMaskAccount() async {
    try {
      final response = await http.get(
        Uri.parse('$backendUrl/wallet-address'),
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['address'] as String?;
      }
      return null;
    } catch (e) {
      print('Error getting MetaMask account: $e');
      return null;
    }
  }

  /// Get wallet balance in POL (fetched via backend with fallback RPCs)
  Future<double> getBalance() async {
    try {
      if (_userAddress == null) return 0;

      // Fetch from backend which has multi-RPC fallback + 30s cache
      final response = await http.get(
        Uri.parse('$backendUrl/wallet-balance'),
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return (data['balance_pol'] as num).toDouble();
      }

      // Fallback: try direct RPC if backend is unreachable
      final balance = await _client.getBalance(_walletAddress);
      final pol = balance.getInWei / BigInt.from(10).pow(18);
      return pol.toDouble();
    } catch (e) {
      print('Error getting balance: $e');
      return 0;
    }
  }

  /// Get transaction history from backend API
  Future<List<Map<String, dynamic>>> getTransactionHistory() async {
    try {
      if (_userAddress == null) return [];

      final response = await http.get(
        Uri.parse('$backendUrl/transactions?address=$_userAddress'),
        headers: {'x-api-key': 'EV_SECRET_123'},
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        return data.cast<Map<String, dynamic>>();
      }
      return [];
    } catch (e) {
      print('Error getting transaction history: $e');
      return [];
    }
  }

  /// Get current charger status from backend
  Future<Map<String, dynamic>?> getChargerStatus(String deviceId) async {
    try {
      final response = await http.get(
        Uri.parse('$backendUrl/charger/$deviceId'),
        headers: {'x-api-key': 'EV_SECRET_123'},
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return null;
    } catch (e) {
      print('Error getting charger status: $e');
      return null;
    }
  }

  /// Get wallet statistics
  Future<Map<String, dynamic>> getWalletStats() async {
    try {
      if (_userAddress == null) return {};

      final response = await http.get(
        Uri.parse('$backendUrl/wallet-stats?address=$_userAddress'),
        headers: {'x-api-key': 'EV_SECRET_123'},
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return {};
    } catch (e) {
      print('Error getting wallet stats: $e');
      return {};
    }
  }

  /// Get real-time charger data
  Future<Map<String, dynamic>?> getLiveChargerData(String deviceId) async {
    try {
      final response = await http.get(
        Uri.parse('$backendUrl/live-charger/$deviceId'),
        headers: {'x-api-key': 'EV_SECRET_123'},
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return null;
    } catch (e) {
      print('Error getting live charger data: $e');
      return null;
    }
  }

  /// Check if user is connected
  bool isConnected() => _userAddress != null;

  /// Get current user address
  String? getUserAddress() => _userAddress;

  /// Disconnect
  void disconnect() {
    _setAddress(_defaultAddress);
  }

  void _setAddress(String address) {
    _userAddress = address;
    _walletAddress = EthereumAddress.fromHex(address);
  }
}
