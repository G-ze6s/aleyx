import 'package:flutter/material.dart';
import 'backend_service.dart';

class PaymentService extends ChangeNotifier {
  BackendService? _backendService;

  void update(BackendService backendService) {
    _backendService = backendService;
  }

  bool _isLoading = false;
  String? _error;

  bool get isLoading => _isLoading || (_backendService?.isLoading ?? false);
  String? get error => _error ?? _backendService?.error;

  void clearError() {
    _error = null;
    notifyListeners();
  }

  Future<String?> sendPayment({
    required String recipientAddress,
    required String amount,
    String token = 'POL',
  }) async {
    if (_backendService == null) {
      _error = 'Backend Service not initialized';
      notifyListeners();
      return null;
    }

    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final double amountValue = double.tryParse(amount) ?? 0.0;
      
      if (!recipientAddress.startsWith('0x') || recipientAddress.length != 42) {
        throw Exception('Invalid recipient address');
      }

      final txHash = await _backendService!.relayPayment(
        recipientAddress: recipientAddress,
        amount: amountValue,
      );

      _isLoading = false;
      notifyListeners();
      return txHash;

    } catch (e) {
      _error = e.toString();
      _isLoading = false;
      notifyListeners();
      return null;
    }
  }
}
