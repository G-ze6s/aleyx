import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../services/backend_service.dart';

class ConfirmTransactionScreen extends StatefulWidget {
  // ... (keep existing constructor) ...
  final Map<String, dynamic> transactionData;
  final bool autoPay;

  const ConfirmTransactionScreen({
    super.key,
    required this.transactionData,
    this.autoPay = false,
  });

  @override
  State<ConfirmTransactionScreen> createState() => _ConfirmTransactionScreenState();
}

class _ConfirmTransactionScreenState extends State<ConfirmTransactionScreen> {
  // ... (keep existing state) ...
  String? _txHash;
  bool _isLoading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.autoPay) {
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted) _confirmPayment();
      });
    }
  }

  Future<void> _confirmPayment() async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final backend = context.read<BackendService>();
      
      final amountStr = widget.transactionData['amount']?.toString() ?? '0.0';
      final amount = double.tryParse(amountStr) ?? 0.0;
      final toAddress = widget.transactionData['to'] as String;
      
      final tx = await backend.relayPayment(
        recipientAddress: toAddress,
        amount: amount,
      );

      if (tx != null) {
        setState(() {
          _txHash = tx;
          _isLoading = false;
        });
        
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('✅ TX: ${tx.length > 12 ? '${tx.substring(0, 10)}...' : tx}'),
              backgroundColor: const Color(0xFFE93B3B),
              duration: const Duration(seconds: 5),
            ),
          );
          // Wait a bit so they see the success, then go home
          Future.delayed(const Duration(seconds: 2), () {
            if (mounted) Navigator.popUntil(context, (route) => route.isFirst);
          });
        }
      } else {
        setState(() {
          _error = backend.error ?? 'Transaction rejected or failed';
          _isLoading = false;
        });
      }
    } catch (e) {
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final to = widget.transactionData['to'] as String;
    final amount = widget.transactionData['amount'] as String;
    final token = widget.transactionData['token'] as String;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Confirm Payment'),
        backgroundColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Amount Card
                  Container(
                    padding: const EdgeInsets.all(32),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                    ),
                    child: Column(
                      children: [
                        Text(
                          '$amount $token',
                          style: const TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'approx. \$--', // Calculate fiat value here
                          style: TextStyle(
                            fontSize: 16,
                            color: Colors.white54,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 32),

                  // Details
                  _buildDetailRow('To', to),
                  const Divider(color: Colors.white10),
                  _buildDetailRow('Network', 'Polygon Amoy'),
                  const Divider(color: Colors.white10),
                  _buildDetailRow('Network Fee', '~ 0.001 MATIC'),
                  if (_txHash != null) ...[  
                    const Divider(color: Colors.white10),
                    _buildDetailRow('TX Hash',
                        '${_txHash!.substring(0, 10)}...${_txHash!.substring(_txHash!.length - 6)}'),
                  ],

                  if (_error != null) ...[
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.red.withValues(alpha: 0.5)),
                      ),
                      child: Text(
                        _error!,
                        style: const TextStyle(color: Colors.red),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],

                  const Spacer(),

                  // Swipe/Slide to confirm (simplified button for now)
                  ElevatedButton(
                    onPressed: _confirmPayment,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      elevation: 8,
                      shadowColor: AppColors.primary.withValues(alpha: 0.4),
                    ),
                    child: const Text(
                      'Confirm & Pay',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 16,
              color: Colors.white54,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
