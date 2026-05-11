import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../services/web3_service.dart';

class WalletScreenClean extends StatefulWidget {
  const WalletScreenClean({super.key});

  @override
  State<WalletScreenClean> createState() => _WalletScreenCleanState();
}

class _WalletScreenCleanState extends State<WalletScreenClean> {
  late Web3Service _web3Service;
  double _balance = 0;
  String _userAddress = '';
  Map<String, dynamic> _stats = {};
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _web3Service = Web3Service();
    _loadWalletData();
  }

  Future<void> _loadWalletData() async {
    try {
      _userAddress = _web3Service.getUserAddress() ?? '';
      final balance = await _web3Service.getBalance();
      final stats = await _web3Service.getWalletStats();
      
      if (mounted) {
        setState(() {
          _balance = balance;
          _stats = stats;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Error: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('WALLET', style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.5)),
        centerTitle: true,
        actions: [
          GestureDetector(
            onTap: _loadWalletData,
            child: Container(
              margin: const EdgeInsets.only(right: 16),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.surfaceLight),
              ),
              child: const Icon(Icons.refresh, color: Colors.white, size: 20),
            ),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Text('LIVE BALANCE', style: TextStyle(color: AppColors.textSecondary, fontSize: 10, letterSpacing: 1.5)),
                  const SizedBox(height: 8),
                  Text(_balance.toStringAsFixed(4), style: const TextStyle(fontSize: 48, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  const Text('POL', style: TextStyle(color: AppColors.primary, fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 20),
                  Text('${_userAddress.substring(0, 12)}...${_userAddress.substring(_userAddress.length - 10)}', style: const TextStyle(color: AppColors.textSecondary, fontFamily: 'monospace', fontSize: 11)),
                  const SizedBox(height: 48),
                  
                  const Align(alignment: Alignment.centerLeft, child: Text('STATISTICS', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, letterSpacing: 1.5))),
                  const SizedBox(height: 16),
                  _buildStatCard('TOTAL SPENT', '\$${(_stats['totalSpent'] ?? 0).toStringAsFixed(2)}'),
                  const SizedBox(height: 12),
                  _buildStatCard('SESSIONS', '${_stats['sessionCount'] ?? 0}'),
                  const SizedBox(height: 12),
                  _buildStatCard('ENERGY', '${(_stats['totalEnergy'] ?? 0).toStringAsFixed(2)} kWh'),
                  const SizedBox(height: 100),
                ],
              ),
            ),
    );
  }

  Widget _buildStatCard(String label, String value) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.surfaceLight),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
          Text(value, style: const TextStyle(color: AppColors.primary, fontSize: 16, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}
