import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:web3dart/web3dart.dart';

import '../../core/theme/app_colors.dart';

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  static const String _defaultAddress =
      '0xb7df390D78204E346F57F55D7B29ef762BbbA8D7';
  static const String _rpcUrl = 'https://rpc-amoy.polygon.technology';
  static const String _backendUrl = 'http://10.195.83.139:8001';

  late Web3Client _web3;
  String _address = _defaultAddress;
  double _balance = 0;
  double _appBalance = 0;
  double _availableMinutes = 0;
  bool _isLoading = true;
  bool _isRefreshing = false;
  List<Map<String, dynamic>> _transactions = [];
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _web3 = Web3Client(_rpcUrl, http.Client());
    _loadAddressThenFetch();
    _startAutoRefresh();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _web3.dispose();
    super.dispose();
  }

  // ── Auto-refresh every 30 s ──────────────────────────────────────────────

  void _startAutoRefresh() {
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _fetchBalance(),
    );
  }

  // ── Load persisted address then fetch everything ─────────────────────────

  Future<void> _loadAddressThenFetch() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('wallet_address') ?? _defaultAddress;
    if (mounted) setState(() => _address = saved);
    await _fetchAll();
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _fetchAll() async {
    await Future.wait([_fetchBalance(), _fetchTransactions(), _fetchAppBalance()]);
  }

  // ── Live balance: first try backend cache, fall back to direct RPC ────────

  Future<void> _fetchBalance() async {
    // 1. Try backend /dashboard-stats (already has cached POL balance)
    try {
      debugPrint('🔄 Fetching balance from $_backendUrl/dashboard-stats ...');
      final resp = await http
          .get(
            Uri.parse('$_backendUrl/dashboard-stats'),
            headers: {'x-api-key': 'EV_SECRET_123'},
          )
          .timeout(const Duration(seconds: 6));
      debugPrint('📡 dashboard-stats status: ${resp.statusCode}');
      if (resp.statusCode == 200) {
        final data = Map<String, dynamic>.from(jsonDecode(resp.body));
        final balStr = (data['balance'] ?? '0').toString().split(' ')[0];
        final bal = double.tryParse(balStr) ?? 0.0;
        debugPrint('✅ Balance parsed: $bal POL');
        if (mounted) setState(() => _balance = bal);
        return; // success — no need to hit RPC
      }
    } catch (e) {
      debugPrint('⚠️ dashboard-stats error: $e');
    }

    // 2. Direct RPC fallback
    try {
      final addr = EthereumAddress.fromHex(_address);
      final bal = await _web3.getBalance(addr);
      final pol = bal.getInWei / BigInt.from(10).pow(18);
      if (mounted) setState(() => _balance = pol.toDouble());
    } catch (_) {
      // RPC error — keep previous balance, don't crash
    }
  }

  // ── App Balance (for charging) ──────────────────────────────────────────

  Future<void> _fetchAppBalance() async {
    try {
      debugPrint('🔄 Fetching app balance from $_backendUrl/topup/balance ...');
      final resp = await http
          .get(
            Uri.parse('$_backendUrl/topup/balance?user_id=default_user'),
            headers: {'x-api-key': 'EV_SECRET_123'},
          )
          .timeout(const Duration(seconds: 6));
      debugPrint('📡 topup/balance status: ${resp.statusCode}');
      if (resp.statusCode == 200) {
        final data = Map<String, dynamic>.from(jsonDecode(resp.body));
        final appBal = (data['app_balance'] ?? 0.0).toDouble();
        final minutes = (data['available_minutes'] ?? 0.0).toDouble();
        debugPrint('✅ App balance: $appBal POL | Available: $minutes min');
        if (mounted) {
          setState(() {
            _appBalance = appBal;
            _availableMinutes = minutes;
          });
        }
      }
    } catch (e) {
      debugPrint('⚠️ app balance error: $e');
    }
  }

  // ── Real transactions from FastAPI ───────────────────────────────────────

  Future<void> _fetchTransactions() async {
    try {
      debugPrint('🔄 Fetching transactions from $_backendUrl/transactions ...');
      final resp = await http
          .get(
            Uri.parse('$_backendUrl/transactions'),
            headers: {'x-api-key': 'EV_SECRET_123'},
          )
          .timeout(const Duration(seconds: 8));
      debugPrint('📡 transactions status: ${resp.statusCode}');
      if (resp.statusCode == 200) {
        final List raw = jsonDecode(resp.body);
        debugPrint('✅ Transactions parsed: ${raw.length} items');
        if (mounted) {
          setState(
            () => _transactions = raw.cast<Map<String, dynamic>>(),
          );
        }
      }
    } catch (e) {
      debugPrint('⚠️ transactions error: $e');
    }
  }

  Future<void> _manualRefresh() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    await _fetchAll();
    if (mounted) setState(() => _isRefreshing = false);
  }

  // ── MetaMask connect dialog ───────────────────────────────────────────────
  // FastAPI CANNOT initiate a MetaMask connection — that is wallet-side only.
  // On mobile the correct approach is:
  //   1. Deep-link to open MetaMask app  →  metamask://
  //   2. User copies their address
  //   3. User pastes it here → saved to SharedPreferences

  Future<void> _showConnectDialog() async {
    await showDialog(
      context: context,
      builder: (_) => _ConnectWalletDialog(
        currentAddress: _address,
        onSaved: (newAddr) async {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('wallet_address', newAddr);
          if (mounted) {
            setState(() {
              _address = newAddr;
              _isLoading = true;
            });
            await _fetchAll();
            if (mounted) setState(() => _isLoading = false);
          }
        },
      ),
    );
  }

  // ── Top-Up Dialog ────────────────────────────────────────────────────────

  Future<void> _showTopUpDialog() async {
    final amountController = TextEditingController();
    
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1a1a1a),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.electric_bolt, color: Colors.orange),
            SizedBox(width: 8),
            Text(
              'Top Up Charging Balance',
              style: TextStyle(color: Colors.white, fontSize: 18),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Transfer POL from your wallet to your app charging balance.',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.7),
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.orange.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.orange.withValues(alpha: 0.3)),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Wallet Balance:',
                        style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                      ),
                      Text(
                        '${_balance.toStringAsFixed(4)} POL',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'App Balance:',
                        style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                      ),
                      Text(
                        '${_appBalance.toStringAsFixed(4)} POL',
                        style: const TextStyle(
                          color: Colors.orange,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(color: Colors.white, fontSize: 18),
              decoration: InputDecoration(
                labelText: 'Amount (POL)',
                labelStyle: const TextStyle(color: AppColors.textSecondary),
                hintText: 'e.g., 0.5',
                hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.3)),
                prefixIcon: const Icon(Icons.account_balance_wallet, color: Colors.orange),
                filled: true,
                fillColor: Colors.black.withValues(alpha: 0.3),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.orange.withValues(alpha: 0.3)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.orange.withValues(alpha: 0.3)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Colors.orange, width: 2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '💡 Tip: 0.05 POL = 1 minute of charging',
              style: TextStyle(
                color: Colors.orange.withValues(alpha: 0.7),
                fontSize: 11,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Cancel',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.6)),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              final amountStr = amountController.text.trim();
              if (amountStr.isEmpty) {
                Navigator.of(ctx).pop();
                return;
              }
              
              final amount = double.tryParse(amountStr);
              if (amount == null || amount <= 0) {
                Navigator.of(ctx).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Please enter a valid amount'),
                    backgroundColor: Colors.red,
                  ),
                );
                return;
              }
              
              if (amount > _balance) {
                Navigator.of(ctx).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Insufficient wallet balance'),
                    backgroundColor: Colors.red,
                  ),
                );
                return;
              }
              
              Navigator.of(ctx).pop();
              await _performTopUp(amount);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text(
              'Top Up',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  // ── Perform Top-Up ───────────────────────────────────────────────────────

  Future<void> _performTopUp(double amount) async {
    // Show loading indicator
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(
        child: CircularProgressIndicator(color: Colors.orange),
      ),
    );

    try {
      debugPrint('💰 Initiating top-up: $amount POL');
      
      final response = await http.post(
        Uri.parse('$_backendUrl/topup/pol'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'EV_SECRET_123',
        },
        body: jsonEncode({
          'amount': amount,
          'user_id': 'default_user',
        }),
      ).timeout(const Duration(seconds: 15));

      Navigator.of(context).pop(); // Close loading dialog

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true) {
          await _fetchAll(); // Refresh all balances
          
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '✅ Top-up successful! +${data['amount_topped_up']} POL',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                backgroundColor: Colors.green,
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        } else {
          throw Exception(data['error'] ?? 'Top-up failed');
        }
      } else {
        throw Exception('Server error: ${response.statusCode}');
      }
    } catch (e) {
      Navigator.of(context).pop(); // Close loading dialog if still open
      debugPrint('❌ Top-up error: $e');
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('❌ Top-up failed: $e'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  // ── Helpers ──────────────────────────────────────────────────────────────

  String _shortAddr(String a) =>
      a.length < 12 ? a : '${a.substring(0, 6)}...${a.substring(a.length - 4)}';

  String _formatTxDate(String raw) {
    if (raw.isEmpty) return '—';
    try {
      final dt = DateTime.parse(raw).toLocal();
      return '${dt.day}/${dt.month}/${dt.year}  ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return raw;
    }
  }

  // ── UI ───────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: const Text(
          'AELYX WALLET',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            letterSpacing: 1.5,
            fontSize: 16,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: _isRefreshing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : IconButton(
                    onPressed: _manualRefresh,
                    icon: const Icon(Icons.refresh, color: Colors.white),
                    tooltip: 'Refresh',
                  ),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          : RefreshIndicator(
              onRefresh: _manualRefresh,
              color: AppColors.primary,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 100),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildBalanceCard(),
                    const SizedBox(height: 16),
                    _buildAppBalanceCard(),
                    const SizedBox(height: 24),
                    _buildWalletAddressRow(),
                    const SizedBox(height: 24),
                    _buildMetaMaskButton(),
                    const SizedBox(height: 32),
                    _buildTransactionsSection(),
                  ],
                ),
              ),
            ),
    );
  }

  // ── Balance Card ─────────────────────────────────────────────────────────

  Widget _buildBalanceCard() {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppColors.primary.withValues(alpha: 0.15),
            Colors.black,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'LIVE BALANCE',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 11,
                  letterSpacing: 2,
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border:
                      Border.all(color: Colors.green.withValues(alpha: 0.4)),
                ),
                child: const Row(
                  children: [
                    CircleAvatar(
                      radius: 4,
                      backgroundColor: Colors.green,
                    ),
                    SizedBox(width: 6),
                    Text(
                      'Amoy Testnet',
                      style: TextStyle(color: Colors.green, fontSize: 10),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _balance.toStringAsFixed(4),
                style: const TextStyle(
                  fontSize: 48,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                  letterSpacing: -1,
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(bottom: 10, left: 10),
                child: Text(
                  'POL',
                  style: TextStyle(
                    color: AppColors.primary,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Polygon Amoy Testnet  ·  auto-refreshes every 30s',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
          ),
        ],
      ),
    );
  }

  // ── App Balance Card (for charging) ──────────────────────────────────────

  Widget _buildAppBalanceCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Colors.orange.withValues(alpha: 0.1),
            Colors.black,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.orange.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'APP BALANCE (FOR CHARGING)',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 10,
                  letterSpacing: 1.5,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.orange.withValues(alpha: 0.4)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.electric_bolt, color: Colors.orange, size: 12),
                    SizedBox(width: 4),
                    Text(
                      'Charging Credits',
                      style: TextStyle(color: Colors.orange, fontSize: 9),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _appBalance.toStringAsFixed(4),
                          style: const TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        const Padding(
                          padding: EdgeInsets.only(bottom: 6, left: 6),
                          child: Text(
                            'POL',
                            style: TextStyle(
                              color: Colors.orange,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '≈ ${_availableMinutes.toStringAsFixed(1)} minutes available',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _showTopUpDialog,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                ),
                icon: const Icon(Icons.add, size: 18),
                label: const Text(
                  'Top Up',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Rate: 0.05 POL/minute · Auto-stops at 0 balance',
            style: TextStyle(
              color: Colors.orange.withValues(alpha: 0.6),
              fontSize: 10,
            ),
          ),
        ],
      ),
    );
  }

  // ── Address Row ──────────────────────────────────────────────────────────

  Widget _buildWalletAddressRow() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF141414),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        children: [
          const Icon(Icons.account_balance_wallet_outlined,
              color: AppColors.textSecondary, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _shortAddr(_address),
              style: const TextStyle(
                fontFamily: 'monospace',
                color: Colors.white70,
                fontSize: 13,
              ),
            ),
          ),
          IconButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _address));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Address copied'),
                  duration: Duration(seconds: 1),
                ),
              );
            },
            icon: const Icon(Icons.copy, size: 16, color: Colors.white38),
            tooltip: 'Copy address',
          ),
        ],
      ),
    );
  }

  // ── MetaMask Connect Button ───────────────────────────────────────────────

  Widget _buildMetaMaskButton() {
    return OutlinedButton.icon(
      onPressed: _showConnectDialog,
      style: OutlinedButton.styleFrom(
        side: const BorderSide(color: Color(0xFFE2761B), width: 1.5),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        padding: const EdgeInsets.symmetric(vertical: 14),
        foregroundColor: const Color(0xFFE2761B),
      ),
      icon: const Icon(Icons.account_balance_wallet, size: 20),
      label: const Text(
        'Connect / Change Wallet',
        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
      ),
    );
  }

  // ── Transactions Section ──────────────────────────────────────────────────

  Widget _buildTransactionsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'RECENT TRANSACTIONS',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                letterSpacing: 2,
                color: AppColors.textSecondary,
              ),
            ),
            Text(
              '${_transactions.length} total',
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 11,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_transactions.isEmpty) _buildEmptyTx() else _buildTxList(),
      ],
    );
  }

  Widget _buildEmptyTx() {
    return Container(
      padding: const EdgeInsets.all(32),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFF141414),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: const Column(
        children: [
          Icon(Icons.receipt_long_outlined, color: Colors.white24, size: 40),
          SizedBox(height: 12),
          Text(
            'No transactions yet',
            style: TextStyle(color: Colors.white38, fontSize: 13),
          ),
          SizedBox(height: 4),
          Text(
            'Start a charging session to see transaction history',
            style: TextStyle(color: Colors.white24, fontSize: 11),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildTxList() {
    return Column(
      children: _transactions.take(20).map((tx) {
        final hash       = (tx['hash']         ?? '').toString();
        final shortHash  = hash.length > 14
            ? '${hash.substring(0, 8)}...${hash.substring(hash.length - 6)}'
            : hash;
        final amount     = tx['amount']?.toString()       ?? '—';
        final status     = (tx['status'] ?? 'Pending').toString();
        final date       = _formatTxDate(tx['date']?.toString() ?? '');
        final energy     = (tx['energy_kwh'] as num?)?.toStringAsFixed(4) ?? '—';
        final duration   = tx['duration_fmt']?.toString()  ?? '--';
        final avgV       = (tx['avg_voltage'] as num?)?.toStringAsFixed(1) ?? '—';
        final avgI       = (tx['avg_current'] as num?)?.toStringAsFixed(2) ?? '—';
        final peakP      = (tx['peak_power']  as num?)?.toStringAsFixed(3) ?? '—';
        final deviceId   = tx['device_id']?.toString()     ?? 'EV001';

        final isCompleted = status.toLowerCase() == 'completed';
        final isPending   = status.toLowerCase().contains('pending');
        final statusColor = isCompleted
            ? Colors.greenAccent
            : isPending ? Colors.orange : Colors.white38;

        return GestureDetector(
          onTap: hash.isEmpty ? null : () => _openExplorer(hash),
          child: Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF141414),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isCompleted
                    ? Colors.green.withValues(alpha: 0.2)
                    : Colors.white10,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Row 1: device + date  |  amount + status ──────────────
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: isCompleted
                                ? Colors.green.withValues(alpha: 0.12)
                                : Colors.orange.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            isCompleted ? Icons.ev_station : Icons.pending_outlined,
                            color: isCompleted ? Colors.greenAccent : Colors.orange,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(deviceId,
                              style: const TextStyle(color: Colors.white,
                                  fontWeight: FontWeight.bold, fontSize: 13)),
                            const SizedBox(height: 2),
                            Text(date,
                              style: const TextStyle(color: Colors.white38, fontSize: 10)),
                          ],
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(amount,
                          style: const TextStyle(color: AppColors.primary,
                              fontWeight: FontWeight.bold, fontSize: 14)),
                        const SizedBox(height: 2),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(status.toUpperCase(),
                            style: TextStyle(color: statusColor,
                                fontSize: 8, fontWeight: FontWeight.bold, letterSpacing: 1)),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // ── Row 2: session stats chips ──────────────────────────────
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _chip(Icons.battery_charging_full, '$energy kWh', Colors.cyanAccent),
                    _chip(Icons.timer_outlined,        duration,       Colors.purpleAccent),
                    _chip(Icons.electrical_services,   '${avgV}V',    Colors.amberAccent),
                    _chip(Icons.flash_on,              '${avgI}A',    Colors.lightBlueAccent),
                    _chip(Icons.speed,                 '${peakP}kW',  Colors.pinkAccent),
                  ],
                ),
                // ── Row 3: tx hash link ────────────────────────────────────
                if (hash.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(Icons.link, color: Colors.white24, size: 12),
                      const SizedBox(width: 4),
                      Text(shortHash,
                        style: const TextStyle(fontFamily: 'monospace',
                            color: Colors.white38, fontSize: 10)),
                      const SizedBox(width: 4),
                      const Icon(Icons.open_in_new, color: Colors.white24, size: 10),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _chip(IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: color),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Future<void> _openExplorer(String hash) async {
    final uri = Uri.parse('https://amoy.polygonscan.com/tx/$hash');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}

// ════════════════════════════════════════════════════════════════════════════
// Connect Wallet Dialog
// Opens MetaMask via deep-link then lets user paste their address.
// Note: FastAPI cannot initiate MetaMask — connection is always client-side.
// ════════════════════════════════════════════════════════════════════════════

class _ConnectWalletDialog extends StatefulWidget {
  final String currentAddress;
  final ValueChanged<String> onSaved;

  const _ConnectWalletDialog({
    required this.currentAddress,
    required this.onSaved,
  });

  @override
  State<_ConnectWalletDialog> createState() => _ConnectWalletDialogState();
}

class _ConnectWalletDialogState extends State<_ConnectWalletDialog> {
  late TextEditingController _ctrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.currentAddress);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  bool _isValidAddress(String addr) =>
      addr.startsWith('0x') && addr.length == 42;

  void _save() {
    final addr = _ctrl.text.trim();
    if (!_isValidAddress(addr)) {
      setState(() =>
          _error = 'Invalid address (must start with 0x, 42 characters)');
      return;
    }
    widget.onSaved(addr);
    Navigator.of(context).pop();
  }

  Future<void> _openMetaMask() async {
    const deepLink = 'metamask://';
    if (await canLaunchUrl(Uri.parse(deepLink))) {
      await launchUrl(Uri.parse(deepLink));
    } else {
      // MetaMask not installed — open Play Store
      await launchUrl(
        Uri.parse(
            'https://play.google.com/store/apps/details?id=io.metamask'),
        mode: LaunchMode.externalApplication,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF1A1A1A),
      shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text(
        'Connect Wallet',
        style:
            TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Step 1 – Open MetaMask
          ElevatedButton.icon(
            onPressed: _openMetaMask,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFE2761B),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            icon: const Icon(Icons.account_balance_wallet,
                color: Colors.white),
            label: const Text(
              'Open MetaMask',
              style: TextStyle(
                  color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            '1. Open MetaMask  →  2. Copy your address  →  3. Paste below',
            style: TextStyle(color: Colors.white38, fontSize: 11),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          // Step 2 – Paste address
          const Text(
            'WALLET ADDRESS',
            style: TextStyle(
                color: Colors.white38, fontSize: 10, letterSpacing: 1.5),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _ctrl,
            style: const TextStyle(
                color: Colors.white, fontFamily: 'monospace', fontSize: 12),
            decoration: InputDecoration(
              hintText: '0x...',
              hintStyle: const TextStyle(color: Colors.white24),
              errorText: _error,
              filled: true,
              fillColor: const Color(0xFF0D0D0D),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              suffixIcon: IconButton(
                onPressed: () async {
                  final data = await Clipboard.getData('text/plain');
                  if (data?.text != null) {
                    _ctrl.text = data!.text!.trim();
                    if (mounted) setState(() => _error = null);
                  }
                },
                icon: const Icon(Icons.paste, color: Colors.white38, size: 18),
                tooltip: 'Paste',
              ),
            ),
            onChanged: (_) => setState(() => _error = null),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child:
              const Text('Cancel', style: TextStyle(color: Colors.white38)),
        ),
        ElevatedButton(
          onPressed: _save,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10)),
          ),
          child:
              const Text('Save', style: TextStyle(color: Colors.white)),
        ),
      ],
    );
  }
}
