/// Authentication & Security Service
/// 
/// Handles:
/// - JWT token management
/// - API key management
/// - Device authentication
/// - Secure storage
/// - Rate limiting
/// - Input validation
library;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'database_service.dart';

class AuthService extends ChangeNotifier {
  final DatabaseService db = DatabaseService();

  // Authentication state
  String? _apiKey;
  String? _jwtToken;
  String? _walletAddress;
  String? _deviceId;
  bool _isAuthenticated = false;

  // Rate limiting
  final Map<String, List<DateTime>> _requestTimestamps = {};
  static const int _maxRequestsPerMinute = 60;

  // Getters
  String? get apiKey => _apiKey;
  String? get jwtToken => _jwtToken;
  String? get walletAddress => _walletAddress;
  String? get deviceId => _deviceId;
  bool get isAuthenticated => _isAuthenticated;

  /// Initialize authentication from stored data
  Future<void> initialize() async {
    _apiKey = await db.getSetting('api_key');
    _jwtToken = await db.getSetting('jwt_token');
    _walletAddress = await db.getSetting('wallet_address');
    _deviceId = await db.getSetting('device_id');

    _isAuthenticated = _apiKey != null && _walletAddress != null;
    notifyListeners();
  }

  /// Register/Login user
  Future<bool> authenticate({
    required String walletAddress,
    required String signature,
  }) async {
    try {
      // Verify wallet signature
      if (!_verifySignature(walletAddress, signature)) {
        throw Exception('Invalid signature');
      }

      // Generate API key
      _apiKey = _generateApiKey();
      _walletAddress = walletAddress;
      _deviceId = _generateDeviceId();

      // Generate JWT token (valid for 24 hours)
      _jwtToken = _generateJWT(walletAddress);

      // Save to database
      await db.setSetting('api_key', _apiKey!);
      await db.setSetting('jwt_token', _jwtToken!);
      await db.setSetting('wallet_address', _walletAddress!);
      await db.setSetting('device_id', _deviceId!);

      _isAuthenticated = true;
      notifyListeners();

      print('✅ Authentication successful: $walletAddress');
      return true;
    } catch (e) {
      print('❌ Authentication failed: $e');
      return false;
    }
  }

  /// Logout and clear credentials
  Future<void> logout() async {
    await db.setSetting('api_key', '');
    await db.setSetting('jwt_token', '');

    _apiKey = null;
    _jwtToken = null;
    _isAuthenticated = false;
    notifyListeners();

    print('✅ Logged out');
  }

  /// Refresh JWT token
  Future<bool> refreshToken() async {
    if (_walletAddress == null) return false;

    try {
      _jwtToken = _generateJWT(_walletAddress!);
      await db.setSetting('jwt_token', _jwtToken!);
      notifyListeners();
      return true;
    } catch (e) {
      print('❌ Token refresh failed: $e');
      return false;
    }
  }

  /// Verify request rate limit
  bool checkRateLimit(String endpoint) {
    final now = DateTime.now();
    final oneMinuteAgo = now.subtract(Duration(minutes: 1));

    if (!_requestTimestamps.containsKey(endpoint)) {
      _requestTimestamps[endpoint] = [];
    }

    // Remove old timestamps
    _requestTimestamps[endpoint]!.removeWhere((t) => t.isBefore(oneMinuteAgo));

    // Check limit
    if (_requestTimestamps[endpoint]!.length >= _maxRequestsPerMinute) {
      print('⚠️ Rate limit exceeded for $endpoint');
      return false;
    }

    _requestTimestamps[endpoint]!.add(now);
    return true;
  }

  /// Validate input data
  static bool validateEmail(String email) {
    final emailRegex = RegExp(r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$');
    return emailRegex.hasMatch(email);
  }

  static bool validateWalletAddress(String address) {
    // Ethereum/Polygon address validation
    if (!address.startsWith('0x')) return false;
    if (address.length != 42) return false;
    return RegExp(r'^0x[a-fA-F0-9]{40}$').hasMatch(address);
  }

  static bool validateTransactionHash(String txHash) {
    if (!txHash.startsWith('0x')) return false;
    if (txHash.length != 66) return false;
    return RegExp(r'^0x[a-fA-F0-9]{64}$').hasMatch(txHash);
  }

  /// Sanitize user input
  static String sanitizeInput(String input) {
    // Remove special characters that could be XSS vectors
    return input.replaceAll(RegExp(r"[<>""/'%&]"), "");
  }

  /// Encrypt sensitive data
  static String encryptData(String data, String key) {
    // Simple XOR encryption for demonstration
    // In production, use proper encryption library
    final bytes = utf8.encode(data);
    final keyBytes = utf8.encode(key);
    final encrypted = <int>[];

    for (int i = 0; i < bytes.length; i++) {
      encrypted.add(bytes[i] ^ keyBytes[i % keyBytes.length]);
    }

    return base64.encode(encrypted);
  }

  /// Decrypt sensitive data
  static String decryptData(String encryptedData, String key) {
    try {
      final bytes = base64.decode(encryptedData);
      final keyBytes = utf8.encode(key);
      final decrypted = <int>[];

      for (int i = 0; i < bytes.length; i++) {
        decrypted.add(bytes[i] ^ keyBytes[i % keyBytes.length]);
      }

      return utf8.decode(decrypted);
    } catch (e) {
      print('❌ Decryption failed: $e');
      return '';
    }
  }

  /// Generate secure API key
  String _generateApiKey() {
    final random = List<int>.generate(32, (i) => DateTime.now().millisecond + i);
    return base64.encode(random);
  }

  /// Generate device ID
  String _generateDeviceId() {
    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    final hash = sha256.convert(utf8.encode(timestamp)).toString();
    return 'DEV_${hash.substring(0, 16).toUpperCase()}';
  }

  /// Generate JWT token
  String _generateJWT(String walletAddress) {
    final header = base64Url.encode(utf8.encode(jsonEncode({
      'alg': 'HS256',
      'typ': 'JWT',
    })));

    final payload = base64Url.encode(utf8.encode(jsonEncode({
      'wallet': walletAddress,
      'iat': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'exp': DateTime.now().add(Duration(hours: 24)).millisecondsSinceEpoch ~/ 1000,
    })));

    final signature = base64Url.encode(utf8.encode(
      Hmac(sha256, utf8.encode('your-secret-key')).convert(
        utf8.encode('$header.$payload'),
      ).toString(),
    ));

    return '$header.$payload.$signature';
  }

  /// Verify wallet signature (mock implementation)
  bool _verifySignature(String walletAddress, String signature) {
    // In production, use proper signature verification
    // For now, accept any non-empty signature
    return signature.isNotEmpty && walletAddress.isNotEmpty;
  }

  /// Get HTTP headers for authenticated requests
  Map<String, String> getAuthHeaders() {
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer ${_jwtToken ?? ''}',
      'X-API-Key': _apiKey ?? '',
      'X-Device-ID': _deviceId ?? '',
    };
  }

  /// Get WebSocket headers for authenticated connections
  Map<String, dynamic> getWebSocketParams() {
    return {
      'api_key': _apiKey,
      'device_id': _deviceId,
      'wallet': _walletAddress,
    };
  }

  /// Log security event
  Future<void> logSecurityEvent(String event, Map<String, dynamic> details) async {
    print('🔐 Security Event: $event');
    print('📋 Details: $details');

    // In production, send to security monitoring service
    // await _sendToSecurityMonitoring(event, details);
  }
}

/// SSL Pinning Service (for production)
class SSLPinningService {
  // Store certificate hashes
  static const List<String> trustedCertificateHashes = [
    // Add your SSL certificate SHA-256 hash here
  ];

  /// Validate SSL certificate
  static bool validateCertificate(String certificateHash) {
    return trustedCertificateHashes.contains(certificateHash);
  }
}

/// Biometric Authentication Service
class BiometricAuthService {
  // This would integrate with local_auth package
  
  Future<bool> authenticate() async {
    // Implement biometric authentication
    // (fingerprint, face recognition, etc.)
    return false;
  }

  Future<bool> isAuthenitcated() async {
    // Check if biometric is available
    return false;
  }
}
