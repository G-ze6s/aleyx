import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../services/web3_service.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late Web3Service _web3Service;
  List<Map<String, dynamic>> _transactions = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _web3Service = Web3Service();
    _loadTransactions();
  }

  Future<void> _loadTransactions() async {
    try {
      final transactions = await _web3Service.getTransactionHistory();
      if (mounted) {
        setState(() {
          _transactions = transactions;
          _isLoading = false;
        });
      }
    } catch (e) {
      print('Error: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('TRANSACTIONS', style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 2.0)),
        backgroundColor: Colors.transparent,
        centerTitle: true,
        actions: [
          GestureDetector(
            onTap: _loadTransactions,
            child: Container(
              margin: const EdgeInsets.only(right: 16),
              padding: const EdgeInsets.all(8),
              child: const Icon(Icons.refresh, color: Colors.white),
            ),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : _transactions.isEmpty
              ? const Center(child: Text('No transactions', style: TextStyle(color: AppColors.textSecondary)))
              : SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Blockchain history', style: TextStyle(color: AppColors.textSecondary, fontSize: 14)),
                      const SizedBox(height: 24),
                      ..._transactions.map((tx) => Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: AppColors.surfaceLight),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        tx['device_id']?.toString().toUpperCase() ?? 'DEVICE',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        tx['timestamp']?.toString() ?? 'N/A',
                                        style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
                                      ),
                                    ],
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: (tx['status'] ?? '').toString().toUpperCase() == 'CONFIRMED' ? const Color(0x1022C55E) : const Color(0x10EAB308),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: (tx['status'] ?? '').toString().toUpperCase() == 'CONFIRMED' ? const Color(0xFF22C55E) : const Color(0xFFEAB308),
                                      ),
                                    ),
                                    child: Text(
                                      (tx['status'] ?? 'PENDING').toString().toUpperCase(),
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.bold,
                                        color: (tx['status'] ?? '').toString().toUpperCase() == 'CONFIRMED' ? const Color(0xFF22C55E) : const Color(0xFFEAB308),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('ENERGY', style: TextStyle(fontSize: 9, color: AppColors.textSecondary)),
                                      const SizedBox(height: 3),
                                      Text('${(tx['energy_kwh'] ?? 0).toStringAsFixed(2)} kWh', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                    ],
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      const Text('PAID', style: TextStyle(fontSize: 9, color: AppColors.textSecondary)),
                                      const SizedBox(height: 3),
                                      Text('${(tx['payment_pol'] ?? 0).toStringAsFixed(4)} POL', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primary)),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Container(height: 1, color: AppColors.surfaceLight),
                              const SizedBox(height: 10),
                              Text('TX: ${tx['tx_hash']?.toString().substring(0, 12) ?? 'N/A'}...', style: const TextStyle(fontSize: 9, color: AppColors.textSecondary, fontFamily: 'monospace')),
                            ],
                          ),
                        ),
                      )),
                      const SizedBox(height: 100),
                    ],
                  ),
                ),
    );
  }
}
