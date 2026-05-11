
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:geolocator/geolocator.dart';
import '../../services/backend_service.dart';
import '../../services/nfc_service.dart';
import '../../services/websocket_service.dart';
import '../../services/robust_websocket_service.dart';
import '../../services/places_service.dart';
import '../profile/profile_screen.dart';
import '../nearby/nearby_places_screen.dart';
import '../charging/ai_range_card.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  int _currentIndex = 0;
  Timer? _statsTimer;
  StreamSubscription? _nfcSubscription;

  // WebSocket for real-time updates
  ChargingWebSocketService? _wsService;
  StreamSubscription<Map<String, dynamic>>? _wsSub;
  
  // NFC Animation State
  late AnimationController _nfcAnimationController;
  bool _showNfcAnimation = false;
  int _nfcPhase = 0; // 0: detecting, 1: verifying, 2: success

  // Dashboard State - STRICTLY from API, defaults to 0
  String _balance = '0.0000 POL';
  double _balanceValue = 0.0; // Numeric balance for animation
  String _health = '0% SOH';
  String _walletAddress = '...';
  String? _currentRecipient;
  // New charging fields
  String _powerKw = '0.0';
  String _currentA = '0.0';
  String _voltage = '0.0';
  String _energyKwh = '0.0';
  String _elapsed = '00:00:00';
  String _remaining = '--';
  String _rangeAdded = '0';
  
  // ============== MICRO-BILLING STATE ==============
  // Time-based billing: 0.05 POL per minute
  double _availableMinutes = 0.0;       // Minutes of charging available
  int _remainingSeconds = 0;            // Remaining seconds of charging
  String _remainingFormatted = '--';    // Formatted remaining time
  bool _billingActive = false;          // Is billing session active?
  String? _billingSessionId;            // Current billing session ID
  double _currentBalance = 0.0;         // Current balance during billing
  double _consumedAmount = 0.0;         // Amount consumed so far
  static const double _ratePerMinute = 0.05;  // POL per minute
  // =================================================
  
  // ============== WALLET BALANCE STATE ==============
  // Separates real wallet from in-app balance
  double _walletBalance = 0.0;   // Real blockchain POL (for top-up)
  double _appBalance = 0.0;      // In-app balance (for charging)
  bool _isTopping = false;       // Top-up in progress
  // =================================================
  
  // Network & NFC state
  bool _isOnline = false;
  String _chargingStatus = 'idle';
  DateTime? _chargingStartedAt;
  Timer? _elapsedTicker;
  
  // Grace period for ESP32 data gaps (keeps animation running during brief disconnections)
  DateTime? _lastChargingDataTime;
  static const int _chargingGracePeriodSec = 6; // 6 seconds grace for ESP delays

  // Live refresh indicator
  String _lastUpdated = '--';
  final bool _refreshPulse = false;

  // Transaction History State
  List<Map<String, dynamic>> _transactions = [];
  bool _isLoadingHistory = false;
  DateTime? _lastHistoryFetch; // Throttle for history refreshes
  
  // Session completion state
  String? _txHash; // Transaction hash from completed session
  
  // Hotel offer state
  NearbyPlace? _topHotel;
  bool _loadingHotel = false;

  @override
  void initState() {
    super.initState();
    _nfcAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _initNFCListener();
    _setupWebSocket();
    _fetchStats();
    _statsTimer = Timer.periodic(const Duration(seconds: 2), (_) => _fetchStats());
    // Load transaction history on startup
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchHistory();
      _fetchTopHotel();
    });
  }

  void _initNFCListener() {
    final nfc = context.read<NFCService>();
    _nfcSubscription = nfc.uriStream.listen((uri) {
      // Accept any URI with an 'address' query parameter
      final address = uri.queryParameters['address'];
      
      if (address != null && address.startsWith('0x') && address.length == 42 && mounted) {
        // Start NFC animation
        _startNfcAnimation();
        
        setState(() {
          _currentRecipient = address;
        });
        
        // Auto-calculate amount from current energy delivered
        // Rate: 0.01 POL per kWh, minimum 0.0001 POL
        double energy = double.tryParse(_energyKwh) ?? 0.0;
        double amount = energy * 0.01; // 0.01 POL per kWh
        if (amount < 0.0001) amount = 0.0001; // minimum tx amount
        
        debugPrint('📱 [NFC] Tap detected!');
        debugPrint('   Receiver: $address');
        debugPrint('   Energy: $_energyKwh kWh');
        debugPrint('   Amount: $amount POL');
        
        _sendNFCPayment(address, amount);
      }
    });
    nfc.startListening();
  }
  
  void _startNfcAnimation() async {
    if (!mounted) return;
    
    setState(() {
      _showNfcAnimation = true;
      _nfcPhase = 0; // Phase 0: Detecting
    });
    _nfcAnimationController.forward(from: 0);
    
    // Phase 1: Verifying after 800ms
    await Future.delayed(const Duration(milliseconds: 800));
    if (mounted) {
      setState(() => _nfcPhase = 1);
      _nfcAnimationController.forward(from: 0);
    }
    
    // Phase 2: Success with 10% OFF after 1200ms
    await Future.delayed(const Duration(milliseconds: 1200));
    if (mounted) {
      setState(() => _nfcPhase = 2);
      _nfcAnimationController.forward(from: 0);
    }
    
    // Hide animation after 2 seconds
    await Future.delayed(const Duration(milliseconds: 2000));
    if (mounted) {
      setState(() => _showNfcAnimation = false);
    }
  }

  /// Auto-send payment when NFC tag is tapped
  Future<void> _sendNFCPayment(String recipientAddress, double amount) async {
    if (!mounted) return;
    
    // Show "Sending..." snackbar
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2)),
            const SizedBox(width: 12),
            Text('Sending $amount POL...'),
          ],
        ),
        backgroundColor: const Color(0xFF1A1A1A),
        duration: const Duration(seconds: 30),
      ),
    );
    
    final backend = context.read<BackendService>();
    final txHash = await backend.relayPayment(
      recipientAddress: recipientAddress,
      amount: amount,
    );
    
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    
    if (txHash != null) {
      // Success
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('✅ Payment Confirmed!', style: TextStyle(fontWeight: FontWeight.bold)),
              Text('$amount POL sent', style: const TextStyle(fontSize: 12)),
              Text('Tx: ${txHash.substring(0, 10)}...', style: const TextStyle(fontSize: 10, fontFamily: 'monospace')),
            ],
          ),
          backgroundColor: Colors.green.shade900,
          duration: const Duration(seconds: 5),
        ),
      );
      // Refresh dashboard and history
      _fetchStats();
      _fetchHistory();
    } else {
      // Error
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('❌ Payment failed: ${backend.error ?? "Unknown error"}'),
          backgroundColor: Colors.red.shade900,
          duration: const Duration(seconds: 5),
        ),
      );
    }
  }

  /// Setup WebSocket for real-time ESP32 data (auto-reconnect with exponential backoff)
  void _setupWebSocket() async {
    _wsSub?.cancel();
    _wsSub = null;
    const wsUrl = 'ws://10.195.83.139:8001/ws/charging';
    
    // Use robust WebSocket service with exponential backoff
    _wsService = ChargingWebSocketService(backendUrl: wsUrl);
    
    // Initialize the WebSocket manager for session tracking
    if (!WebSocketManager.instance.isInitialized) {
      WebSocketManager.instance.initialize(
        backendUrl: wsUrl,
        config: const WebSocketConfig(
          baseReconnectDelayMs: 1000,
          maxReconnectDelayMs: 30000,
          maxReconnectAttempts: 0, // Infinite retries
          heartbeatIntervalSec: 30,
          connectionTimeoutSec: 10,
          queueMessages: true,
        ),
        onStateChange: (state) {
          if (mounted) {
            setState(() {
              _isOnline = state == WebSocketState.connected;
            });
          }
          debugPrint('🔌 WebSocket state: $state');
        },
        onReconnected: () {
          debugPrint('✅ WebSocket reconnected - refreshing data');
          if (mounted) {
            _fetchStats();
            _fetchHistory();
          }
        },
        onError: (error) {
          debugPrint('❌ WebSocket error: $error');
        },
      );
    }
    
    try {
      await _wsService!.connect();
      _wsSub = _wsService!.listen().listen(
        (update) {
          final type = update['type'];
          
          // ============================================================
          // PRODUCTION STATE MACHINE: Handle global session states
          // ============================================================
          if (type == 'live_charging' && mounted) {
            final status = update['status']?.toString() ?? '';
            
            // Handle different production states
            switch (status) {
              case 'IDLE':
                // Check grace period before going idle (ESP32 may reconnect)
                final bool withinGracePeriod = _lastChargingDataTime != null &&
                    DateTime.now().difference(_lastChargingDataTime!).inSeconds < _chargingGracePeriodSec;
                
                if (withinGracePeriod && _chargingStatus.toLowerCase() == 'charging') {
                  // Still within grace period - don't reset yet
                  debugPrint('⏳ IDLE received but within grace period - waiting for ESP32 reconnection');
                  break;
                }
                
                // Grace period expired or not charging - reset to zeros
                setState(() {
                  _chargingStatus = 'idle';
                  _voltage = '0';
                  _currentA = '0';
                  _powerKw = '0';
                  _energyKwh = '0';
                  _elapsed = '0s';
                  _rangeAdded = '0';
                  _billingActive = false;
                  _currentBalance = 0.0;
                  _consumedAmount = 0.0;
                  _remaining = '--';
                  _lastChargingDataTime = null; // Clear grace timer
                });
                _stopElapsedTicker();
                debugPrint('🔄 System reset to IDLE - all values zeroed');
                break;
              
              case 'CONNECTING':
                // Trigger plug animation (2 seconds)
                // Reset timer to start from 0 for new session
                _stopElapsedTicker();
                setState(() {
                  _chargingStatus = 'connecting';
                  _elapsed = '0s';
                  _voltage = '0';
                  _currentA = '0';
                  _powerKw = '0';
                  _energyKwh = '0';
                  _rangeAdded = '0';
                });
                // Start timer from 0 immediately
                _startElapsedTicker(elapsedSeconds: 0);
                debugPrint('🔌 CONNECTING - Starting plug animation (timer reset to 0)');
                break;
              
              case 'CHARGING_STARTED':
                // Animation complete, but charging not started yet
                setState(() {
                  _chargingStatus = 'charging_started';
                });
                debugPrint('⚡ CHARGING_STARTED - Ready to receive ESP32 data');
                break;
              
              case 'CHARGING':
                // Active charging - update live data
                setState(() {
                  _isOnline = true;
                  _chargingStatus = 'charging';
                  _lastChargingDataTime = DateTime.now(); // Track for grace period
                  
                  // Format all values to 2 decimal places
                  final double power = (update['power_kw'] ?? 0).toDouble();
                  final double current = (update['current'] ?? 0).toDouble();
                  final double voltage = (update['voltage'] ?? 0).toDouble();
                  final double energy = (update['energy_kwh'] ?? 0).toDouble();
                  
                  _powerKw = power.toStringAsFixed(2);
                  _currentA = current.toStringAsFixed(2);
                  _voltage = voltage.toStringAsFixed(2);
                  _energyKwh = energy.toStringAsFixed(2);
                  
                  // Calculate range added: ~5km per kWh
                  _rangeAdded = '+${(energy * 5).toStringAsFixed(2)}';
                  
                  // Don't sync duration from backend - use local timer
                  // This prevents issues when backend sends old duration values
                });
                // Start elapsed ticker if not started (ticker should already be running from CONNECTING)
                // Only start from 0 if somehow missed CONNECTING state
                if (mounted && _elapsedTicker == null) {
                  _startElapsedTicker(elapsedSeconds: 0);
                }
                break;
              
              case 'FINALIZING':
                // Payment processing - clear grace timer since we're stopping for real
                setState(() {
                  _chargingStatus = 'finalizing';
                  _lastChargingDataTime = null;
                });
                _stopElapsedTicker();
                debugPrint('💳 FINALIZING - Processing payment...');
                break;
              
              case 'COMPLETED':
                // Session complete - show success
                final paymentPol = update['payment_pol']?.toString() ?? '';
                final txHashValue = update['tx_hash']?.toString() ?? '';
                final finalEnergy = update['energy_kwh']?.toString() ?? '0';
                final durationSec = int.tryParse(update['duration']?.toString() ?? '0') ?? 0;
                final deviceId = update['device_id']?.toString() ?? 'EV001';
                
                // Format duration as HH:MM:SS
                final hours = durationSec ~/ 3600;
                final minutes = (durationSec % 3600) ~/ 60;
                final seconds = durationSec % 60;
                final durationFmt = '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
                
                setState(() {
                  _chargingStatus = 'completed';
                  _lastChargingDataTime = null; // Clear grace timer on completion
                  if (txHashValue.isNotEmpty) {
                    _txHash = txHashValue;
                  }
                  _energyKwh = finalEnergy;
                });
                _stopElapsedTicker();
                debugPrint('✅ COMPLETED - Session finished. TX: $txHashValue');
                
                // Show transaction details modal
                if (mounted && txHashValue.isNotEmpty && txHashValue != 'failed') {
                  // Build transaction object for the modal
                  final completedTx = {
                    'date': DateTime.now().toIso8601String(),
                    'amount': '$paymentPol POL',
                    'status': 'Completed',
                    'hash': txHashValue,
                    'device_id': deviceId,
                    'energy_kwh': finalEnergy,
                    'duration_fmt': durationFmt,
                    'duration_sec': durationSec,
                    'avg_voltage': _voltage,
                    'avg_current': _currentA,
                    'peak_power': _powerKw,
                  };
                  
                  // Show a brief success notification first
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('✅ Payment confirmed: $paymentPol POL'),
                      backgroundColor: const Color(0xFF4CAF50),
                      duration: const Duration(seconds: 3),
                    ),
                  );
                  
                  // Then show the transaction details modal after a short delay
                  Future.delayed(const Duration(milliseconds: 500), () {
                    if (mounted) {
                      _showTransactionDetails(completedTx);
                    }
                  });
                }
                
                // Refresh data after a short delay
                Future.delayed(const Duration(milliseconds: 1000), () {
                  if (mounted) {
                    _fetchStats();
                    _fetchHistory();
                  }
                });
                break;
              
              case 'FAILED':
                // Error state
                setState(() {
                  _chargingStatus = 'failed';
                });
                debugPrint('❌ FAILED - Session error: ${update['error'] ?? 'Unknown error'}');
                break;
            }
            
            // Legacy: Handle session_state for backward compatibility
            final sessionState = update['session_state']?.toString() ?? '';
            if (sessionState == 'ramping' && mounted) {
              debugPrint('⚡ Session ramping up...');
            }
          }
          // ============================================================
          
          // Session state machine events (legacy compatibility)
          if (type == 'session_started' && mounted) {
            debugPrint('🔋 Session started: ${update['session_id']} | Locked: ${update['locked_amount']} POL');
            _fetchStats();
          }
          if (type == 'session_complete' && mounted) {
            debugPrint('✅ Session complete: ${update['session_id']} | Refund: ${update['settlement']?['refund_amount'] ?? 0} POL');
            _stopElapsedTicker();
            _fetchHistory();
            _fetchStats();
          }
          
          // ============== MICRO-BILLING EVENTS ==============
          // Billing session started
          if (type == 'billing_started' && mounted) {
            final availableMins = (update['available_minutes'] ?? 0.0).toDouble();
            debugPrint('💰 Billing started: ${update['session_id']} | Available: ${availableMins.toStringAsFixed(1)} min');
            setState(() {
              _billingActive = true;
              _billingSessionId = update['session_id'] as String?;
              _availableMinutes = availableMins;
              _currentBalance = (update['locked_amount'] ?? 0.0).toDouble();
              _consumedAmount = 0.0;
              _remaining = update['remaining_formatted'] ?? '--';
            });
            _startElapsedTicker(elapsedSeconds: 0);
          }
          
          // Real-time billing update (every second)
          if (type == 'billing_update' && mounted) {
            setState(() {
              _currentBalance = (update['current_balance'] ?? 0.0).toDouble();
              _consumedAmount = (update['consumed_amount'] ?? 0.0).toDouble();
              _remainingSeconds = (update['remaining_seconds'] ?? 0) as int;
              _remainingFormatted = update['remaining_formatted'] ?? '--';
              _remaining = _remainingFormatted;
              _energyKwh = (update['energy_kwh'] ?? 0.0).toString();
              _powerKw = (update['power_kw'] ?? 0.0).toString();
              _elapsed = update['elapsed_formatted'] ?? _elapsed;
            });
          }
          
          // Billing session completed
          if (type == 'billing_complete' && mounted) {
            final consumed = (update['consumed_amount'] ?? 0.0).toDouble();
            final refund = (update['refund_amount'] ?? 0.0).toDouble();
            debugPrint('✅ Billing complete: ${update['session_id']} | Consumed: ${consumed.toStringAsFixed(3)} POL | Refund: ${refund.toStringAsFixed(3)} POL');
            setState(() {
              _billingActive = false;
              _billingSessionId = null;
              _currentBalance = 0.0;
              _consumedAmount = 0.0;
              _remaining = '--';
            });
            _stopElapsedTicker();
            _fetchStats();
            _fetchHistory();
          }
          
          // Handle live_charging with billing data
          if (type == 'live_charging' && update['billing_active'] == true && mounted) {
            setState(() {
              _billingActive = true;
              _billingSessionId = update['billing_session_id'] as String?;
              _currentBalance = (update['current_balance'] ?? 0.0).toDouble();
              _consumedAmount = (update['consumed_amount'] ?? 0.0).toDouble();
              _remainingSeconds = (update['remaining_seconds'] ?? 0) as int;
              _remainingFormatted = update['remaining_formatted'] ?? '--';
              _remaining = _remainingFormatted;
            });
          }
          // =================================================
          
          // Legacy events (backward compatibility)
          if (type == 'charging_complete' && mounted) {
            _stopElapsedTicker();
            _fetchHistory();
            _fetchStats();
          }
          if ((type == 'charging_update' || type == 'payment_confirmed') && mounted) {
            _fetchStats();
            _fetchHistory();
          }
        },
        onDone: () {
          debugPrint('⚠️ WS closed — reconnecting with exponential backoff');
          _scheduleReconnect(1);
        },
        onError: (e) {
          debugPrint('⚠️ WS error: $e — reconnecting with exponential backoff');
          _scheduleReconnect(1);
        },
      );
    } catch (e) {
      debugPrint('❌ WS connect failed: $e — retrying with exponential backoff');
      _scheduleReconnect(1);
    }
  }
  
  /// Reconnect with exponential backoff
  void _scheduleReconnect(int attempt) {
    if (!mounted) return;
    
    // Exponential backoff: min(baseDelay * 2^attempt, maxDelay) + jitter
    const baseDelayMs = 1000;
    const maxDelayMs = 30000;
    
    final exponentialDelay = baseDelayMs * (1 << attempt.clamp(0, 10));
    final cappedDelay = exponentialDelay.clamp(baseDelayMs, maxDelayMs);
    
    // Add jitter (±20%)
    final jitter = (cappedDelay * 0.2 * (DateTime.now().millisecond / 1000 - 0.5)).toInt();
    final finalDelay = cappedDelay + jitter;
    
    debugPrint('⏳ WebSocket reconnecting in ${finalDelay}ms (attempt $attempt)');
    
    Future.delayed(Duration(milliseconds: finalDelay), () {
      if (mounted) {
        _setupWebSocket();
      }
    });
  }

  // ---- Elapsed ticker helpers ----

  int _parseElapsed(String hms) {
    try {
      final p = hms.split(':');
      if (p.length == 3) {
        return int.parse(p[0]) * 3600 + int.parse(p[1]) * 60 + int.parse(p[2]);
      }
    } catch (_) {}
    return 0;
  }

  void _startElapsedTicker({required int elapsedSeconds}) {
    _chargingStartedAt = DateTime.now().subtract(Duration(seconds: elapsedSeconds));
    if (_elapsedTicker != null) return; // already running
    _elapsedTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _chargingStartedAt == null) return;
      final delta = DateTime.now().difference(_chargingStartedAt!);
      setState(() {
        _elapsed =
            '${delta.inHours.toString().padLeft(2, '0')}:'
            '${(delta.inMinutes % 60).toString().padLeft(2, '0')}:'
            '${(delta.inSeconds % 60).toString().padLeft(2, '0')}';
      });
    });
  }

  void _stopElapsedTicker() {
    _elapsedTicker?.cancel();
    _elapsedTicker = null;
    _chargingStartedAt = null;
  }

  Future<void> _fetchStats() async {
    if (!mounted) return;
    final backend = context.read<BackendService>();
    final stats = await backend.getDashboardStats();
    
    if (stats != null && mounted) {
      final balanceStr = stats['balance'] ?? '0.0000 POL';
      final numericBalance = double.tryParse(balanceStr.split(' ')[0]) ?? 0.0;
      
      // ============== MICRO-BILLING: Parse billing data ==============
      final availableMins = (stats['available_minutes'] ?? 0.0).toDouble();
      final remainingSecs = (stats['remaining_seconds'] ?? 0) as int? ?? 0;
      final remainingFmt = stats['remaining_formatted'] ?? stats['remaining_time'] ?? '--';
      final billingActive = stats['billing_active'] ?? false;
      final billingSessionId = stats['billing_session_id'] as String?;
      final currentBal = (stats['current_balance'] ?? 0.0).toDouble();
      final consumedAmt = (stats['consumed_amount'] ?? 0.0).toDouble();
      // ===============================================================
      
      // ============== WALLET BALANCE: Parse both balances ==============
      final walletBal = (stats['wallet_balance'] ?? 0.0).toDouble();
      final appBal = (stats['app_balance'] ?? 0.0).toDouble();
      // =================================================================
      
      setState(() {
        _isOnline = true;
        _balance = balanceStr;
        _balanceValue = numericBalance;
        _health = stats['health'] ?? '0% SOH';
        
        // Format live stats to 2 decimal places
        final double p = double.tryParse(stats['power_kw']?.toString() ?? '0') ?? 0.0;
        final double c = double.tryParse(stats['current']?.toString() ?? '0') ?? 0.0;
        final double v = double.tryParse(stats['voltage']?.toString() ?? '0') ?? 0.0;
        final double e = double.tryParse(stats['energy_kwh']?.toString() ?? '0') ?? 0.0;
        
        // Update charging status with grace period for ESP32 delays
        final statusFromApi = stats['status'] ?? 'idle';
        
        // If we have power data, update last charging time and show live values
        if (p > 0.1) {
          _lastChargingDataTime = DateTime.now();
          _powerKw = p.toStringAsFixed(2);
          _currentA = c.toStringAsFixed(2);
          _voltage = v.toStringAsFixed(2);
          _energyKwh = e.toStringAsFixed(2);
          _rangeAdded = '+${(e * 5).toStringAsFixed(2)}';
          _elapsed = stats['elapsed'] ?? '00:00:00';
          _chargingStatus = statusFromApi;
        } else {
          // Power dropped - check grace period before going idle
          final bool withinGracePeriod = _lastChargingDataTime != null &&
              DateTime.now().difference(_lastChargingDataTime!).inSeconds < _chargingGracePeriodSec;
          
          if (withinGracePeriod && _chargingStatus.toLowerCase() == 'charging') {
            // Still within grace period - maintain charging status but show last known values
            // Don't reset display values during temporary ESP32 gaps
            debugPrint('⏳ ESP32 grace period: ${_chargingGracePeriodSec - DateTime.now().difference(_lastChargingDataTime!).inSeconds}s remaining');
          } else {
            // Grace period expired or was never charging - reset to idle
            _powerKw = '0.0';
            _currentA = '0.0';
            _voltage = '0.0';
            _energyKwh = '0.0';
            _rangeAdded = '0';
            _elapsed = '00:00:00';
            _chargingStatus = statusFromApi.toLowerCase() == 'finalizing' ? 'finalizing' : 'idle';
            _lastChargingDataTime = null;
          }
        }
        _remaining = stats['remaining'] ?? '--';
        _lastUpdated = TimeOfDay.fromDateTime(DateTime.now()).format(context);
        
        // Set recipient from latest transaction if available
        final recipient = stats['recipient'] ?? '';
        if (recipient.isNotEmpty) {
          _currentRecipient = recipient;
        }
        
        final addr = backend.currentWalletAddress;
        if (addr != null) {
          _walletAddress = addr.length > 10 
              ? '${addr.substring(0, 6)}...${addr.substring(addr.length - 4)}'
              : addr;
        }
        
        // ============== WALLET BALANCE: Update both balances ==============
        _walletBalance = walletBal;
        _appBalance = appBal;
        // =================================================================
        
        // ============== MICRO-BILLING: Update billing state ==============
        _availableMinutes = availableMins;
        _remainingSeconds = remainingSecs;
        _remainingFormatted = remainingFmt;
        _billingActive = billingActive;
        _billingSessionId = billingSessionId;
        if (billingActive) {
          _currentBalance = currentBal;
          _consumedAmount = consumedAmt;
          _remaining = remainingFmt;  // Override remaining with billing remaining time
        }
        // =================================================================
      });
      // Sync local elapsed ticker with real API status
      if (_chargingStatus.toLowerCase() == 'charging') {
        _startElapsedTicker(elapsedSeconds: _parseElapsed(_elapsed));
      } else {
        _stopElapsedTicker();
      }
    } else if (mounted) {
       setState(() {
          _isOnline = false;
          _balance = '0.0000 POL';
          _health = '0% SOH';
          _powerKw = '0.0';
          _currentA = '0.0';
          _voltage = '0.0';
          _energyKwh = '0.0';
          _elapsed = '00:00:00';
          _remaining = '--';
          _rangeAdded = '0';
       });
    }

    // Update history if on history tab
    if (_currentIndex == 1) {
      _fetchHistory();
    }
  }

  Future<void> _fetchHistory({bool force = false}) async {
    if (_isLoadingHistory) {
      debugPrint('⏳ [History] Already loading, skipping...');
      return;
    }
    // Throttle: skip if last fetch was less than 10 seconds ago (unless forced or initial load)
    final now = DateTime.now();
    if (!force && _lastHistoryFetch != null && _transactions.isNotEmpty) {
      final elapsed = now.difference(_lastHistoryFetch!).inSeconds;
      if (elapsed < 10) {
        debugPrint('⏳ [History] Throttled (${10 - elapsed}s remaining)');
        return;
      }
    }
    _lastHistoryFetch = now;
    debugPrint('🔄 [History] Starting fetch...');
    // Only show loading spinner on initial load (when no data yet)
    final isInitialLoad = _transactions.isEmpty;
    if (isInitialLoad && mounted) {
      setState(() => _isLoadingHistory = true);
    }
    try {
      final backend = context.read<BackendService>();
      debugPrint('📡 [History] Calling backend.getTransactions()...');
      final history = await backend.getTransactions().timeout(
        const Duration(seconds: 10),
        onTimeout: () {
          debugPrint('⏰ [History] Request timed out after 10s');
          return <Map<String, dynamic>>[];
        },
      );
      debugPrint('✅ [History] Fetched ${history.length} transactions');
      if (mounted) {
        // Only update UI if data actually changed (compare by count or hash)
        final hasNewData = history.length != _transactions.length ||
            (history.isNotEmpty && _transactions.isNotEmpty &&
             history.first['hash'] != _transactions.first['hash']);
        if (hasNewData || isInitialLoad) {
          setState(() {
            _transactions = history;
            _isLoadingHistory = false;
          });
        }
        // No setState if data is same - keeps UI stable
      }
    } catch (e, stackTrace) {
      debugPrint('❌ [History] fetch error: $e');
      debugPrint('📋 [History] stack: $stackTrace');
      if (mounted && _isLoadingHistory) setState(() => _isLoadingHistory = false);
    }
  }

  Future<void> _fetchTopHotel() async {
    if (_loadingHotel) return;
    setState(() => _loadingHotel = true);
    
    try {
      // Get current location
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        debugPrint('⚠️ [Hotel] Location services disabled');
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          debugPrint('⚠️ [Hotel] Location permission denied');
          return;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        debugPrint('⚠️ [Hotel] Location permission denied forever');
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      // Fetch hotels within 1km
      final hotels = await PlacesService.fetchHotels(
        latitude: position.latitude,
        longitude: position.longitude,
      );

      if (hotels.isNotEmpty && mounted) {
        // Sort by rating and get the top one
        hotels.sort((a, b) => b.rating.compareTo(a.rating));
        setState(() {
          _topHotel = hotels.first;
          _loadingHotel = false;
        });
        debugPrint('🏨 [Hotel] Top hotel: ${_topHotel!.name} (${_topHotel!.rating}⭐)');
      } else {
        setState(() => _loadingHotel = false);
      }
    } catch (e) {
      debugPrint('❌ [Hotel] Error fetching: $e');
      if (mounted) setState(() => _loadingHotel = false);
    }
  }

  // ============== TOP-UP DIALOG ==============
  // Shows dialog to top-up app balance from real wallet
  void _showTopUpDialog() {
    final TextEditingController amountController = TextEditingController(text: '0.1');
    
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (dialogContext) => Container(
        padding: EdgeInsets.only(
          left: 24,
          right: 24,
          top: 24,
          bottom: MediaQuery.of(dialogContext).viewInsets.bottom + 24,
        ),
        decoration: const BoxDecoration(
          color: Color(0xFF111111),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: Color(0xFFE93B3B), width: 2)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFE93B3B), Color(0xFFFF6B6B)],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.add_circle_outline, color: Colors.white, size: 24),
                ),
                const SizedBox(width: 12),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('TOP UP BALANCE',
                      style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                    Text('Transfer POL from wallet to app',
                      style: TextStyle(color: Colors.white38, fontSize: 12)),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 24),
            
            // Wallet Balance Info
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.account_balance_wallet, color: Colors.white54, size: 20),
                  const SizedBox(width: 12),
                  const Text('Available in Wallet:',
                    style: TextStyle(color: Colors.white54, fontSize: 12)),
                  const Spacer(),
                  Text('${_walletBalance.toStringAsFixed(2)} POL',
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            const SizedBox(height: 16),
            
            // Amount Input
            const Text('AMOUNT TO TOP UP', 
              style: TextStyle(color: Colors.white38, fontSize: 10, letterSpacing: 1)),
            const SizedBox(height: 8),
            TextField(
              controller: amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.05),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                suffixText: 'POL',
                suffixStyle: const TextStyle(color: Color(0xFFE93B3B), fontWeight: FontWeight.bold),
                hintText: '0.0',
                hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.2)),
              ),
            ),
            const SizedBox(height: 8),
            
            // Quick amounts
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [0.05, 0.1, 0.25, 0.5].map((amount) {
                return GestureDetector(
                  onTap: () => amountController.text = amount.toString(),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text('$amount POL',
                      style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 8),
            
            // Estimated minutes
            Builder(
              builder: (builderContext) {
                final amount = double.tryParse(amountController.text) ?? 0.0;
                final minutes = amount / _ratePerMinute;
                return Text(
                  '≈ ${minutes.toStringAsFixed(1)} minutes of charging @ ${_ratePerMinute.toStringAsFixed(2)} POL/min',
                  style: const TextStyle(color: Colors.greenAccent, fontSize: 11),
                );
              },
            ),
            const SizedBox(height: 24),
            
            // Confirm Button
            SizedBox(
              width: double.infinity,
              height: 56,
              child: ElevatedButton(
                onPressed: () {
                  final amount = double.tryParse(amountController.text) ?? 0.0;
                  if (amount <= 0) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      const SnackBar(content: Text('Please enter a valid amount'), backgroundColor: Colors.red),
                    );
                    return;
                  }
                  if (amount > _walletBalance) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      const SnackBar(content: Text('Insufficient wallet balance'), backgroundColor: Colors.red),
                    );
                    return;
                  }
                  
                  Navigator.pop(dialogContext);
                  _performTopUp(amount);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFE93B3B),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 4,
                ),
                child: const Text('CONFIRM TOP UP',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, letterSpacing: 1, fontSize: 16)),
              ),
            ),
          ],
          ),
        ),
      ),
    );
  }

  Future<void> _performTopUp(double amount) async {
    if (!mounted) return;
    
    setState(() => _isTopping = true);
    
    try {
      final backend = context.read<BackendService>();
      final result = await backend.topUpBalance(amount: amount);
      
      if (!mounted) return;
      
      if (result != null && result['success'] == true) {
        setState(() {
          _appBalance = (result['new_app_balance'] ?? _appBalance).toDouble();
          _availableMinutes = (result['available_minutes'] ?? _availableMinutes).toDouble();
        });
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ Added ${amount.toStringAsFixed(2)} POL to app balance'),
            backgroundColor: Colors.green.shade700,
          ),
        );
        
        // Refresh stats to get updated wallet balance
        _fetchStats();
      } else {
        final error = result?['error'] ?? 'Top-up failed';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('❌ $error'), backgroundColor: Colors.red),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _isTopping = false);
    }
  }
  // ============================================

  @override
  void dispose() {
    _statsTimer?.cancel();
    _elapsedTicker?.cancel();
    _nfcSubscription?.cancel();
    _wsSub?.cancel();
    _nfcAnimationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Scaffold(
          backgroundColor: const Color(0xFF050505),
          body: SafeArea(
            child: Column(
              children: [
                // Top Bar
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                       const Text(
                         'AELYX',
                         style: TextStyle(
                           color: Colors.white,
                           fontSize: 20,
                           fontWeight: FontWeight.w900,
                           letterSpacing: 2,
                         ),
                       ),
                       GestureDetector(
                         onTap: () {
                           setState(() => _currentIndex = 3);
                         },
                         child: Container(
                           width: 40,
                           height: 40,
                           decoration: BoxDecoration(
                             shape: BoxShape.circle,
                             border: Border.all(color: const Color(0xFFE93B3B)),
                             color: const Color(0xFF1A1A1A),
                           ),
                           child: const Icon(Icons.person, color: Color(0xFFE93B3B), size: 20),
                         ),
                       ),
                    ],
                  ),
                ),
                
                // Content
                Expanded(
                  child: IndexedStack(
                    index: _currentIndex,
                    children: [
                      RefreshIndicator(
                        onRefresh: () async {
                          await _fetchStats();
                          await _fetchHistory(force: true);
                        },
                        backgroundColor: const Color(0xFF1A1A1A),
                        color: const Color(0xFFE93B3B),
                        child: _buildDashboard(),
                      ),
                      _buildHistory(),
                      NearbyPlacesScreen(showEntertainment: _chargingStatus.toLowerCase() == 'charging'), 
                      const ProfileScreen(),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: _buildBottomNav(),
        ),
        
        // NFC Tapping Animation Overlay
        if (_showNfcAnimation) _buildNfcAnimationOverlay(),
      ],
    );
  }

  Widget _buildDashboard() {
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(
        children: [
          // 1. Balance Card
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: const LinearGradient(
                colors: [Color(0xFF1E1E1E), Color(0xFF101010)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: 8, height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _refreshPulse
                                ? Colors.white
                                : (_isOnline ? Colors.greenAccent : const Color(0xFFE93B3B)),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(_isOnline ? 'LIVE · SYNCING EVERY 2S' : 'NETWORK STATUS: OFFLINE',
                          style: TextStyle(
                            color: _isOnline ? Colors.greenAccent.withValues(alpha: 0.7) : Colors.white38,
                            fontSize: 10, letterSpacing: 1.5, fontWeight: FontWeight.bold)),
                      ],
                    ),
                    Icon(Icons.hexagon_outlined, color: const Color(0xFFE93B3B), size: 20),
                  ],
                ),
                const SizedBox(height: 8),
                const Text('Bhuvanesh',
                  style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                const Text('AVAILABLE BALANCE',
                  style: TextStyle(color: Colors.white38, fontSize: 10, letterSpacing: 1)),
                const SizedBox(height: 8),
                
                // ============== WALLET BALANCE SECTION ==============
                // Shows blockchain wallet balance + app balance
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('WALLET',
                            style: TextStyle(color: Colors.white24, fontSize: 8, letterSpacing: 1)),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 400),
                                transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: child),
                                child: Text(
                                  _walletBalance.toStringAsFixed(2),
                                  key: ValueKey<double>(_walletBalance),
                                  style: const TextStyle(color: Colors.white54, fontSize: 16, fontWeight: FontWeight.w600),
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Text('POL',
                                style: TextStyle(color: Color(0xFFE93B3B), fontSize: 10, fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 1,
                      height: 30,
                      color: Colors.white12,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          const Text('APP BALANCE',
                            style: TextStyle(color: Colors.greenAccent, fontSize: 8, letterSpacing: 1)),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 400),
                                transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: child),
                                child: Text(
                                  _appBalance.toStringAsFixed(2),
                                  key: ValueKey<double>(_appBalance),
                                  style: const TextStyle(color: Colors.greenAccent, fontSize: 20, fontWeight: FontWeight.w900),
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Text('POL',
                                style: TextStyle(color: Colors.greenAccent, fontSize: 12, fontWeight: FontWeight.bold)),
                            ],
                          ),
                          Text(
                            '~${_availableMinutes.toStringAsFixed(1)} min',
                            style: const TextStyle(color: Colors.white38, fontSize: 9),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 1,
                      height: 30,
                      color: Colors.white12,
                    ),
                    // TOP-UP BUTTON
                    Expanded(
                      child: GestureDetector(
                        onTap: _isTopping ? null : _showTopUpDialog,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFFE93B3B), Color(0xFFFF6B6B)],
                            ),
                            borderRadius: BorderRadius.circular(8),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFFE93B3B).withValues(alpha: 0.3),
                                blurRadius: 8,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: _isTopping
                              ? const SizedBox(
                                  width: 20, height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.add_circle_outline, color: Colors.white, size: 14),
                                    SizedBox(width: 4),
                                    Text('TOP UP',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // ====================================================
                
                // Original total balance display (now shows total = wallet + app)
                const Text('TOTAL BALANCE',
                  style: TextStyle(color: Colors.white24, fontSize: 8, letterSpacing: 1)),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 500),
                      transitionBuilder: (child, animation) {
                        return FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.3),
                              end: Offset.zero,
                            ).animate(CurvedAnimation(
                              parent: animation,
                              curve: Curves.easeOutCubic,
                            )),
                            child: child,
                          ),
                        );
                      },
                      child: Text(
                        _balanceValue.toStringAsFixed(2),
                        key: ValueKey<double>(_balanceValue),
                        style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(_balance.split(' ').length > 1 ? _balance.split(' ')[1] : 'POL',
                      style: const TextStyle(color: Color(0xFFE93B3B), fontSize: 16, fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(_walletAddress,
                      style: const TextStyle(color: Colors.white54, fontFamily: 'monospace', fontSize: 12)),
                    const Spacer(),
                    const Icon(Icons.circle, size: 6, color: Color(0xFFE93B3B)),
                    const SizedBox(width: 6),
                    const Text('VALID UNTIL 12/28',
                      style: TextStyle(color: Colors.white38, fontSize: 10, letterSpacing: 1)),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.sync, size: 10, color: Colors.white24),
                    const SizedBox(width: 4),
                    Text('Updated $_lastUpdated',
                      style: const TextStyle(color: Colors.white24, fontSize: 9, letterSpacing: 0.8)),
                    const Spacer(),
                    Text(
                      _chargingStatus.toUpperCase(),
                      style: TextStyle(
                        color: _chargingStatus.toLowerCase() == 'charging'
                            ? Colors.greenAccent
                            : Colors.white24,
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // 2. Car Image with Charging Progress Ring Overlay
          Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: double.infinity,
                height: 220,
                // Box decoration removed as requested
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: AnimatedOpacity(
                    opacity: _chargingStatus.toLowerCase() == 'charging' ? 0.3 : 1.0,
                    duration: const Duration(milliseconds: 300),
                    child: Image.asset(
                      'assets/images/car.png',
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) => const Center(
                        child: Icon(Icons.directions_car, color: Colors.white24, size: 80),
                      ),
                    ),
                  ),
                ),
              ),
              // Progress ring overlay when charging
              if (_chargingStatus.toLowerCase() == 'charging')
                _buildChargingProgressRing(),
            ],
          ),
          const SizedBox(height: 20),

          // 3. Stat Cards Grid — 2 columns, 4 rows
          // Row 1: Power + Range Added
          Row(children: [
            Expanded(child: _buildStatCard(
              icon: Icons.bolt, value: _powerKw, unit: 'kW',
              label: 'POWER', subLabel: '230V x 16A',
            )),
            const SizedBox(width: 12),
            Expanded(child: _buildStatCard(
              icon: Icons.add_road, value: _rangeAdded, unit: 'km',
              label: 'ESTIMATED RANGE', badge: 'ADDED',
            )),
          ]),
          const SizedBox(height: 12),
          // Row 2: Current + Voltage
          Row(children: [
            Expanded(child: _buildStatCard(
              icon: Icons.flash_on, value: _currentA, unit: 'A',
              label: 'CURRENT',
            )),
            const SizedBox(width: 12),
            Expanded(child: _buildStatCard(
              icon: Icons.electrical_services, value: _voltage, unit: 'V',
              label: 'VOLTAGE',
            )),
          ]),
          const SizedBox(height: 12),
          // Row 3: Delivered + Elapsed
          Row(children: [
            Expanded(child: _buildStatCard(
              icon: Icons.battery_charging_full, value: _energyKwh, unit: 'kWh',
              label: 'DELIVERED',
            )),
            const SizedBox(width: 12),
            Expanded(child: _buildStatCard(
              icon: Icons.timer_outlined, value: _elapsed, unit: '',
              label: 'ELAPSED',
            )),
          ]),
          
          // Row 4: AI Distance Estimation (Self-aware AI)
          AIDistanceEstimationCard(
            currentSoc: _calculateEstimatedSoc(),
            energyDeliveredKwh: double.tryParse(_energyKwh) ?? 0.0,
            isCharging: _chargingStatus.toLowerCase() == 'charging',
          ),
          
          // 5. Receiver Address Card (shows after NFC tap)
          if (_currentRecipient != null && _currentRecipient!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                color: const Color(0xFF111111),
                border: Border.all(color: const Color(0xFFE93B3B).withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE93B3B).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.nfc, color: Color(0xFFE93B3B), size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('RECEIVER ADDRESS',
                          style: TextStyle(color: Colors.white38, fontSize: 9, letterSpacing: 1.5, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Text(
                          '${_currentRecipient!.substring(0, 6)}...${_currentRecipient!.substring(_currentRecipient!.length - 4)}',
                          style: const TextStyle(color: Colors.white, fontSize: 14, fontFamily: 'monospace', fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                  const Icon(Icons.check_circle, color: Colors.greenAccent, size: 18),
                ],
              ),
            ),
          ],

          // 6. Quick Actions - Find EV Stations
          const SizedBox(height: 20),
          GestureDetector(
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => NearbyPlacesScreen(
                    showEntertainment: _chargingStatus.toLowerCase() == 'charging',
                  ),
                ),
              );
            },
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: LinearGradient(
                  colors: _chargingStatus.toLowerCase() == 'charging'
                      ? [const Color(0xFF2D1B69), const Color(0xFF1A0A3E)]
                      : [const Color(0xFF1E1E1E), const Color(0xFF141414)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border.all(
                  color: _chargingStatus.toLowerCase() == 'charging'
                      ? Colors.purpleAccent.withOpacity(0.3)
                      : const Color(0xFFE93B3B).withOpacity(0.2),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: _chargingStatus.toLowerCase() == 'charging'
                          ? Colors.purpleAccent.withOpacity(0.2)
                          : const Color(0xFFE93B3B).withOpacity(0.15),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(
                      _chargingStatus.toLowerCase() == 'charging'
                          ? Icons.celebration
                          : Icons.ev_station,
                      color: _chargingStatus.toLowerCase() == 'charging'
                          ? Colors.purpleAccent
                          : const Color(0xFFE93B3B),
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _chargingStatus.toLowerCase() == 'charging'
                              ? 'EXPLORE NEARBY'
                              : 'FIND STATIONS',
                          style: TextStyle(
                            color: _chargingStatus.toLowerCase() == 'charging'
                                ? Colors.purpleAccent
                                : const Color(0xFFE93B3B),
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _chargingStatus.toLowerCase() == 'charging'
                              ? 'Restaurants, Cafes & More'
                              : 'Nearby EV Charging Stations',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _chargingStatus.toLowerCase() == 'charging'
                              ? 'While your car charges, explore entertainment nearby'
                              : 'Find the closest charging stations on the map',
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.arrow_forward_ios,
                    color: _chargingStatus.toLowerCase() == 'charging'
                        ? Colors.purpleAccent
                        : const Color(0xFFE93B3B),
                    size: 18,
                  ),
                ],
              ),
            ),
          ),

          // 7. Hotel Offer Card (Ad)
          if (_topHotel != null) ...[
            const SizedBox(height: 20),
            _buildHotelOfferCard(),
          ],

          // 8. P2P Charger Network Card
          const SizedBox(height: 20),
          _buildP2PChargerCard(),

          const SizedBox(height: 40),
        ],
      ),
    );
  }
  
  // -- Helper Widgets for Dashboard --

  /// Calculate estimated SOC based on energy delivered and typical EV battery
  double _calculateEstimatedSoc() {
    // Typical mid-range EV battery: 60 kWh
    const batteryCapacity = 60.0;
    final energyDelivered = double.tryParse(_energyKwh) ?? 0.0;
    
    // Assume starting SOC of 20% (typical charge start), add delivered energy
    final startingSoc = 20.0;
    final addedSoc = (energyDelivered / batteryCapacity) * 100;
    final currentSoc = (startingSoc + addedSoc).clamp(0.0, 100.0);
    
    return currentSoc;
  }

  Widget _buildStatCard({required IconData icon, required String value, required String unit, required String label, String? subLabel, String? badge}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF141414),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE93B3B).withValues(alpha: 0.15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, color: const Color(0xFFE93B3B), size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Flexible(
                      child: Text(label, 
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white38, fontSize: 9, letterSpacing: 1, fontWeight: FontWeight.bold)),
                    ),
                    if (badge != null) ...[
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE93B3B).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(badge, style: const TextStyle(color: Color(0xFFE93B3B), fontSize: 8, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          RichText(
            text: TextSpan(
              text: value,
              style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
              children: [
                if (unit.isNotEmpty)
                  TextSpan(text: ' $unit', style: const TextStyle(color: Colors.white38, fontSize: 13)),
              ],
            ),
          ),
          if (subLabel != null) ...[
            const SizedBox(height: 4),
            Text(subLabel, style: const TextStyle(color: Colors.white24, fontSize: 10)),
          ],
        ],
      ),
    );
  }

  Widget _buildHotelOfferCard() {
    if (_topHotel == null) return const SizedBox.shrink();
    
    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => const NearbyPlacesScreen(
              initialTabIndex: 1, // Open Hotels tab directly
            ),
          ),
        ).then((_) {
          // Optional: could trigger a specific action when returning
        });
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            colors: [Color(0xFF2D1B69), Color(0xFF1A0A3E)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          border: Border.all(
            color: Colors.purpleAccent.withOpacity(0.3),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.purpleAccent.withOpacity(0.1),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFFD700), Color(0xFFFFA500)],
                    ),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    '🔥 10% OFF',
                    style: TextStyle(
                      color: Colors.black,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.greenAccent.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.greenAccent.withOpacity(0.5)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.star, color: Colors.amber, size: 12),
                      const SizedBox(width: 4),
                      Text(
                        _topHotel!.rating.toStringAsFixed(1),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Colors.purpleAccent.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Center(
                    child: Text(
                      '🏨',
                      style: TextStyle(fontSize: 24),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'TOP RATED NEARBY',
                        style: TextStyle(
                          color: Colors.purpleAccent,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _topHotel!.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          if (_topHotel!.isOpen) ...[
                            Container(
                              width: 6,
                              height: 6,
                              decoration: const BoxDecoration(
                                color: Colors.greenAccent,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Text(
                              'Open Now',
                              style: TextStyle(
                                color: Colors.greenAccent,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          const Icon(
                            Icons.location_on,
                            color: Colors.white54,
                            size: 12,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _topHotel!.distanceText,
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.05),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Colors.white.withOpacity(0.1),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                        children: [
                          const TextSpan(text: 'Tap to view on map • '),
                          TextSpan(
                            text: '${_topHotel!.totalRatings} reviews',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.arrow_forward_ios,
                    color: Colors.purpleAccent,
                    size: 16,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // -- P2P Charger Network Card --
  Widget _buildP2PChargerCard() {
    return GestureDetector(
      onTap: () => Navigator.pushNamed(context, '/p2p-map'),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              const Color(0xFF8247E5).withOpacity(0.15),
              const Color(0xFF8247E5).withOpacity(0.05),
            ],
          ),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: const Color(0xFF8247E5).withOpacity(0.3),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: const Color(0xFF8247E5).withOpacity(0.2),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(
                Icons.home_work,
                color: Color(0xFF8247E5),
                size: 28,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        'P2P CHARGERS',
                        style: TextStyle(
                          color: Color(0xFF8247E5),
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.5,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF34C759),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          '3 NEARBY',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 8,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Rent Home Chargers',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Book chargers from homeowners • Save up to 40%',
                    style: TextStyle(
                      color: Colors.white54,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.arrow_forward_ios,
              color: Color(0xFF8247E5),
              size: 18,
            ),
          ],
        ),
      ),
    );
  }

  // -- Transaction Details Modal --
  void _showTransactionDetails(Map<String, dynamic> tx) {
    final rawDate = tx['date']?.toString() ?? '';
    final date = rawDate.isNotEmpty ? rawDate.split('T')[0].split(' ')[0] : 'Unknown Date';
    final time = rawDate.contains('T')
        ? rawDate.split('T')[1].substring(0, 5)
        : rawDate.contains(' ') && rawDate.split(' ').length > 1
            ? rawDate.split(' ')[1].substring(0, 5)
            : '';
    final amount = tx['amount']?.toString() ?? '0.000000 POL';
    final status = tx['status']?.toString() ?? 'Pending';
    final hash = tx['hash']?.toString() ?? '';
    final deviceId = (tx['device_id']?.toString() ?? 'EV001').toUpperCase();
    final energyKwh = double.tryParse(tx['energy_kwh']?.toString() ?? '0') ?? 0.0;
    final durationFmt = tx['duration_fmt']?.toString() ?? '--';
    // Note: duration_sec available in tx for future use
    final avgVoltage = double.tryParse(tx['avg_voltage']?.toString() ?? '0') ?? 0.0;
    final avgCurrent = double.tryParse(tx['avg_current']?.toString() ?? '0') ?? 0.0;
    final peakPower = double.tryParse(tx['peak_power']?.toString() ?? '0') ?? 0.0;
    final isConfirmed = status.toLowerCase() == 'completed' || status.toLowerCase() == 'confirmed';

    HapticFeedback.mediumImpact();
    
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => Container(
        decoration: const BoxDecoration(
          color: Color(0xFF1A1A1A),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Handle bar
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isConfirmed
                        ? Colors.green.withValues(alpha: 0.15)
                        : const Color(0xFFE93B3B).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.ev_station,
                    color: isConfirmed ? Colors.greenAccent : const Color(0xFFE93B3B),
                    size: 28,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Charger $deviceId',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        time.isNotEmpty ? '$date at $time' : date,
                        style: const TextStyle(color: Colors.white54, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: isConfirmed
                        ? Colors.green.withValues(alpha: 0.2)
                        : const Color(0xFFE93B3B).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    status.toUpperCase(),
                    style: TextStyle(
                      color: isConfirmed ? Colors.greenAccent : const Color(0xFFE93B3B),
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            // Stats Grid
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF0D0D0D),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  _buildDetailRow('Energy Consumed', '${energyKwh.toStringAsFixed(3)} kWh', Icons.bolt),
                  const Divider(color: Colors.white10, height: 20),
                  _buildDetailRow('Duration', durationFmt, Icons.timer),
                  const Divider(color: Colors.white10, height: 20),
                  _buildDetailRow('Amount Paid', amount, Icons.payments),
                  if (avgVoltage > 0) ...[
                    const Divider(color: Colors.white10, height: 20),
                    _buildDetailRow('Avg Voltage', '${avgVoltage.toStringAsFixed(1)} V', Icons.electric_meter),
                  ],
                  if (avgCurrent > 0) ...[
                    const Divider(color: Colors.white10, height: 20),
                    _buildDetailRow('Avg Current', '${avgCurrent.toStringAsFixed(2)} A', Icons.electrical_services),
                  ],
                  if (peakPower > 0) ...[
                    const Divider(color: Colors.white10, height: 20),
                    _buildDetailRow('Peak Power', '${peakPower.toStringAsFixed(2)} kW', Icons.speed),
                  ],
                ],
              ),
            ),
            // Transaction Hash
            if (hash.isNotEmpty) ...[
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D0D0D),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'TRANSACTION HASH',
                      style: TextStyle(color: Colors.white38, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 1),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            hash,
                            style: const TextStyle(color: Colors.white70, fontSize: 11, fontFamily: 'monospace'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: hash));
                            HapticFeedback.lightImpact();
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Hash copied to clipboard'),
                                backgroundColor: Color(0xFF1A1A1A),
                                duration: Duration(seconds: 2),
                              ),
                            );
                          },
                          icon: const Icon(Icons.copy, color: Colors.white38, size: 18),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          final url = Uri.parse('https://amoy.polygonscan.com/tx/$hash');
                          if (await canLaunchUrl(url)) {
                            await launchUrl(url, mode: LaunchMode.externalApplication);
                          }
                        },
                        icon: const Icon(Icons.open_in_new, size: 16),
                        label: const Text('View on PolygonScan'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFE93B3B),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            SizedBox(height: MediaQuery.of(context).padding.bottom + 12),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value, IconData icon) {
    return Row(
      children: [
        Icon(icon, color: const Color(0xFFE93B3B), size: 20),
        const SizedBox(width: 12),
        Expanded(
          child: Text(label, style: const TextStyle(color: Colors.white54, fontSize: 13)),
        ),
        Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
      ],
    );
  }

  // -- Charging Progress Ring Widget --
  Widget _buildChargingProgressRing() {
    // Parse energy for progress (assume max ~50 kWh for a typical session)
    final energy = double.tryParse(_energyKwh) ?? 0.0;
    final progressValue = (energy / 50.0).clamp(0.0, 1.0);
    
    return Container(
      width: 180,
      height: 180,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF00FF88).withValues(alpha: 0.3),
            blurRadius: 30,
            spreadRadius: 5,
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Background ring
          SizedBox(
            width: 160,
            height: 160,
            child: CircularProgressIndicator(
              value: 1.0,
              strokeWidth: 8,
              backgroundColor: Colors.transparent,
              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF1A1A1A)),
            ),
          ),
          // Progress ring with animation
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: progressValue),
            duration: const Duration(milliseconds: 800),
            curve: Curves.easeOutCubic,
            builder: (context, value, child) {
              return SizedBox(
                width: 160,
                height: 160,
                child: CircularProgressIndicator(
                  value: value,
                  strokeWidth: 8,
                  strokeCap: StrokeCap.round,
                  backgroundColor: Colors.transparent,
                  valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF00FF88)),
                ),
              );
            },
          ),
          // Spinning indicator for active charging
          SizedBox(
            width: 175,
            height: 175,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(
                const Color(0xFFE93B3B).withValues(alpha: 0.5),
              ),
            ),
          ),
          // Center content
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.bolt, color: Color(0xFF00FF88), size: 28),
              const SizedBox(height: 4),
              Text(
                _energyKwh,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  letterSpacing: -0.5,
                ),
              ),
              const Text(
                'kWh',
                style: TextStyle(
                  color: Colors.white54,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF00FF88).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _elapsed,
                  style: const TextStyle(
                    color: Color(0xFF00FF88),
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // -- Transaction History View --
  
  Widget _buildHistory() {
    // Only show full-screen spinner on initial load with no data
    if (_isLoadingHistory && _transactions.isEmpty) {
      return const Center(child: CircularProgressIndicator(color: Color(0xFFE93B3B)));
    }
    if (_transactions.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Custom illustration: EV charger with receipt
            SizedBox(
              width: 120,
              height: 120,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Background glow
                  Container(
                    width: 100,
                    height: 100,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          const Color(0xFFE93B3B).withValues(alpha: 0.15),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                  // Outer ring
                  Container(
                    width: 90,
                    height: 90,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white10, width: 2),
                    ),
                  ),
                  // Inner circle
                  Container(
                    width: 70,
                    height: 70,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF141414),
                      border: Border.all(color: Colors.white10, width: 1),
                    ),
                    child: const Icon(
                      Icons.receipt_long_outlined,
                      size: 32,
                      color: Colors.white24,
                    ),
                  ),
                  // Decorative dots
                  Positioned(
                    top: 10,
                    right: 20,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFFE93B3B).withValues(alpha: 0.5),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 15,
                    left: 15,
                    child: Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFFE93B3B).withValues(alpha: 0.3),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'No Transactions Yet',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 48),
              child: Text(
                'Your charging history will appear here after your first session',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white38, fontSize: 13, height: 1.4),
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: () => _fetchHistory(force: true),
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Refresh'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1A1A1A),
                foregroundColor: const Color(0xFFE93B3B),
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: Color(0xFFE93B3B), width: 1),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _fetchHistory(force: true),
      color: const Color(0xFFE93B3B),
      child: ListView.builder(
        padding: const EdgeInsets.all(24),
        itemCount: _transactions.length,
        itemBuilder: (context, index) {
          final tx = _transactions[index];
          final rawDate = tx['date']?.toString() ?? '';
          final date = rawDate.isNotEmpty
              ? rawDate.split('T')[0].split(' ')[0]
              : 'Unknown Date';
          final time = rawDate.contains('T')
              ? rawDate.split('T')[1].substring(0, 5)
              : rawDate.contains(' ') && rawDate.split(' ').length > 1
                  ? rawDate.split(' ')[1].substring(0, 5)
                  : '';
          final amount = tx['amount']?.toString() ?? '0.000000 POL';
          final status = tx['status']?.toString() ?? 'Pending';
          final hash = tx['hash']?.toString() ?? '';
          final deviceId = (tx['device_id']?.toString() ?? 'EV001').toUpperCase();
          final energyKwh = double.tryParse(tx['energy_kwh']?.toString() ?? '0') ?? 0.0;
          final durationFmt = tx['duration_fmt']?.toString() ?? '--';
          final isConfirmed = status.toLowerCase() == 'completed' ||
                              status.toLowerCase() == 'confirmed';

          return GestureDetector(
            onTap: () => _showTransactionDetails(tx),
            child: Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF141414),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isConfirmed
                            ? Colors.green.withValues(alpha: 0.12)
                            : const Color(0xFFE93B3B).withValues(alpha: 0.1),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.ev_station,
                        color: isConfirmed ? Colors.greenAccent : const Color(0xFFE93B3B),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                deviceId,
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                              const Spacer(),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: isConfirmed
                                      ? Colors.green.withValues(alpha: 0.15)
                                      : const Color(0xFFE93B3B).withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  status.toUpperCase(),
                                  style: TextStyle(
                                    color: isConfirmed ? Colors.greenAccent : const Color(0xFFE93B3B),
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            time.isNotEmpty ? '$date  $time' : date,
                            style: const TextStyle(color: Colors.white38, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(height: 1, color: Colors.white.withValues(alpha: 0.05)),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Energy
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('ENERGY', style: TextStyle(color: Colors.white38, fontSize: 9, letterSpacing: 1, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 2),
                        Text('${energyKwh.toStringAsFixed(3)} kWh',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                      ],
                    ),
                    // Duration
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const Text('DURATION', style: TextStyle(color: Colors.white38, fontSize: 9, letterSpacing: 1, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 2),
                        Text(durationFmt,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                      ],
                    ),
                    // Amount
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Text('PAID', style: TextStyle(color: Colors.white38, fontSize: 9, letterSpacing: 1, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 2),
                        Text('- $amount',
                            style: const TextStyle(
                                color: Color(0xFFE93B3B), fontWeight: FontWeight.bold, fontSize: 13)),
                      ],
                    ),
                  ],
                ),
                if (hash.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(Icons.touch_app, color: Colors.white12, size: 12),
                      const SizedBox(width: 4),
                      Text(
                        'Tap for details',
                        style: const TextStyle(color: Colors.white24, fontSize: 10),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          );
        },
      ),
    );
  }
  
  // -- Bottom Nav --
  
  Widget _buildBottomNav() {
    return Container(
      margin: const EdgeInsets.all(24),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF141414),
        borderRadius: BorderRadius.circular(40),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _buildNavItem(Icons.grid_view, 0),
          _buildNavItem(Icons.receipt_long, 1),
          _buildNavItem(Icons.map, 2), 
          _buildNavItem(Icons.settings, 3),
        ],
      ),
    );
  }

  Widget _buildNavItem(IconData icon, int index) {
    final isSelected = _currentIndex == index || (index > 1 && _currentIndex == index); // Simple logic
    // Actually only 0 and 1 are functional views. 2 and 3 are placeholders.
    // If user strict about views, I map receipt (1) to view 1.
    return GestureDetector(
      onTap: () {
        setState(() => _currentIndex = index);
        if (index == 1) _fetchHistory();
      },
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFE93B3B) : Colors.transparent,
          shape: BoxShape.circle,
        ),
        child: Icon(
          icon, 
          color: isSelected ? Colors.white : Colors.white24,
          size: 24,
        ),
      ),
    );
  }
  
  Widget _buildNfcAnimationOverlay() {
    String phaseText;
    IconData phaseIcon;
    Color phaseColor;
    
    switch (_nfcPhase) {
      case 0:
        phaseText = 'Detecting NFC...';
        phaseIcon = Icons.nfc;
        phaseColor = Colors.blueAccent;
        break;
      case 1:
        phaseText = 'Verifying Payment...';
        phaseIcon = Icons.verified_user;
        phaseColor = Colors.orangeAccent;
        break;
      case 2:
        phaseText = '✓ 10% Discount Applied!';
        phaseIcon = Icons.check_circle;
        phaseColor = Colors.greenAccent;
        break;
      default:
        phaseText = 'Processing...';
        phaseIcon = Icons.hourglass_empty;
        phaseColor = Colors.white;
    }
    
    return Positioned.fill(
      child: Container(
        color: Colors.black.withOpacity(0.7),
        child: Center(
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.8, end: 1.0).animate(
              CurvedAnimation(
                parent: _nfcAnimationController,
                curve: Curves.easeOutBack,
              ),
            ),
            child: FadeTransition(
              opacity: _nfcAnimationController,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 40),
                padding: const EdgeInsets.all(32),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      phaseColor.withOpacity(0.2),
                      phaseColor.withOpacity(0.1),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(
                    color: phaseColor.withOpacity(0.5),
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: phaseColor.withOpacity(0.3),
                      blurRadius: 30,
                      spreadRadius: 10,
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Animated Icon
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: phaseColor.withOpacity(0.2),
                        border: Border.all(color: phaseColor, width: 3),
                      ),
                      child: Icon(
                        phaseIcon,
                        size: 40,
                        color: phaseColor,
                      ),
                    ),
                    const SizedBox(height: 24),
                    // Phase Text
                    Text(
                      phaseText,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: phaseColor,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                      ),
                    ),
                    if (_nfcPhase == 2) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFFD700), Color(0xFFFFA500)],
                          ),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Text(
                          '🎉 SPECIAL OFFER ACTIVATED',
                          style: TextStyle(
                            color: Colors.black,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.0,
                          ),
                        ),
                      ),
                    ],
                    if (_nfcPhase < 2) ...[
                      const SizedBox(height: 16),
                      SizedBox(
                        width: 30,
                        height: 30,
                        child: CircularProgressIndicator(
                          strokeWidth: 3,
                          valueColor: AlwaysStoppedAnimation<Color>(phaseColor),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
