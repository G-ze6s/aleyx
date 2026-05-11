import 'package:flutter/material.dart';
import 'dart:async';
import '../services/websocket_service.dart';
import '../services/nfc_service.dart';

/// Complete EV Charging Page with WebSocket Integration
/// 
/// This widget demonstrates:
/// - Real-time connection status
/// - Live sensor data streaming
/// - Payment processing via Polygon blockchain
/// - Transaction confirmation handling
/// - Error management and reconnection
/// 
/// Usage:
/// ```dart
/// MaterialApp(
///   home: ChargingPageWithWebSocket(),
/// )
/// ```

class ChargingPageWithWebSocket extends StatefulWidget {
  final String backendUrl;
  
  const ChargingPageWithWebSocket({
    this.backendUrl = 'ws://10.195.83.139:8001/ws/charging',
    super.key,
  });

  @override
  State<ChargingPageWithWebSocket> createState() =>
      _ChargingPageWithWebSocketState();
}

class _ChargingPageWithWebSocketState extends State<ChargingPageWithWebSocket> {
  late ChargingWebSocketService wsService;
  late StreamSubscription<Map<String, dynamic>> updateSubscription;
  
  // Connection state
  bool isConnected = false;
  String connectionStatus = 'Disconnected';
  
  // Real sensor data (replace with actual values from EV charger)
  double voltage = 230.0;
  double current = 0.0;
  double powerKw = 0.0;
  double energyKwh = 0.0;
  double soc = 75.0;
  String chargerStatus = 'idle';

  // Optional recipient address read via NFC
  String? _recipientAddress;
  StreamSubscription<Uri>? _nfcUriSub;
  
  // Payment state
  bool isProcessing = false;
  String? latestTxHash;
  String? latestBlockNumber;
  String? latestStatus;
  List<Map<String, dynamic>> transactionHistory = [];

  @override
  void initState() {
    super.initState();
    _initializeWebSocket();
    _initNFCListener();
  }

  /// Initialize WebSocket connection
  Future<void> _initializeWebSocket() async {
    wsService = ChargingWebSocketService(
      backendUrl: widget.backendUrl,
    );
    
    try {
      await wsService.connect();
      setState(() {
        isConnected = true;
        connectionStatus = '✅ Connected';
      });
      
      // Start listening for updates
      _listenForUpdates();
      
      // Start simulating real charger data (replace with actual sensor reads)
      _startSensorSimulation();
      
    } catch (e) {
      setState(() {
        isConnected = false;
        connectionStatus = '❌ Connection Failed: $e';
      });
      _showErrorDialog('Connection Failed', e.toString());
    }
  }

  /// Listen for real-time updates from backend
  void _listenForUpdates() {
    updateSubscription = wsService.listen().listen(
      (update) {
        final type = update['type'] as String?;
        
        switch (type) {
          case 'payment_confirmed':
            _handlePaymentConfirmed(update);
            break;
          case 'payment_sent':
            _handlePaymentSent(update);
            break;
          case 'charging_update':
            _handleChargingUpdate(update);
            break;
          case 'error':
            _handleServerError(update);
            break;
          default:
            print('Unknown message type: $type');
        }
      },
      onError: (error) {
        print('❌ WebSocket Error: $error');
        setState(() {
          isConnected = false;
          connectionStatus = '❌ WebSocket Error';
        });
      },
      onDone: () {
        print('WebSocket closed');
        setState(() {
          isConnected = false;
          connectionStatus = '❌ Connection Closed';
        });
      },
    );
  }

  /// Initialize NFC listener to capture recipient address from tags
  void _initNFCListener() {
    final nfc = NFCService();
    _nfcUriSub = nfc.uriStream.listen((uri) {
      final addr = uri.queryParameters['address'];
      if (addr != null && addr.startsWith('0x')) {
        setState(() {
          _recipientAddress = addr;
        });
        print('🔗 NFC recipient address set: $addr');
      }
    });
    nfc.startListening();
  }

  /// Simulate real sensor data (replace with actual charger integration)
  void _startSensorSimulation() {
    // In production, replace this with actual sensor data from:
    // - CAN Bus reader
    // - MQTT subscriber
    // - Serial port reader
    // - HTTP sensor API
    
    Timer.periodic(const Duration(milliseconds: 500), (timer) {
      if (!mounted || !isConnected) {
        timer.cancel();
        return;
      }
      
      if (chargerStatus == 'charging') {
        setState(() {
          // Simulate vehicle charging
          current = 12.5; // Amps
          voltage = 230.0; // Volts
          powerKw = (voltage * current) / 1000; // Calculate power
          energyKwh += (powerKw * 0.5) / 3600; // Add energy (0.5s * 3600s/hour)
        });
      }
    });
  }

  /// Handle payment confirmation from backend
  void _handlePaymentConfirmed(Map<String, dynamic> data) {
    final txHash = data['tx_hash'] as String? ?? 'Unknown';
    final blockNumber = data['block_number'] as int? ?? 0;
    final gasUsed = data['gas_used'] as int? ?? 0;
    final amount = data['payment_pol'] ?? 0.0001;
    
    setState(() {
      latestTxHash = txHash;
      latestBlockNumber = blockNumber.toString();
      latestStatus = 'Confirmed ✅';
      isProcessing = false;
      
      // Add to history
      transactionHistory.insert(0, {
        'tx_hash': txHash,
        'block': blockNumber,
        'amount': amount,
        'gas': gasUsed,
        'timestamp': DateTime.now(),
      });
    });
    
    // Show success dialog
    _showSuccessDialog(
      'Payment Confirmed!',
      'TX: ${txHash.substring(0, 20)}...\n'
      'Block: $blockNumber\n'
      'Gas Used: $gasUsed\n'
      'Amount: $amount POL',
      data['explorer_url'] ?? '',
    );
    
    print('✅ Payment Confirmed: $txHash');
  }

  /// Handle payment sent (pending confirmation)
  void _handlePaymentSent(Map<String, dynamic> data) {
    setState(() {
      latestStatus = 'Pending ⏳';
      isProcessing = true;
    });
    print('📤 Payment Sent (awaiting confirmation)');
  }

  /// Handle broadcast updates from other clients
  void _handleChargingUpdate(Map<String, dynamic> data) {
    print('📡 Update from another charger: ${data['device_id']}');
    // Update UI if needed
  }

  /// Handle server errors
  void _handleServerError(Map<String, dynamic> data) {
    final error = data['message'] as String? ?? 'Unknown error';
    setState(() {
      isProcessing = false;
      latestStatus = 'Error ❌';
    });
    _showErrorDialog('Server Error', error);
  }

  /// Start charging and send payment
  Future<void> _startChargingSession() async {
    if (!isConnected) {
      _showErrorDialog('Connection Error', 'Not connected to server');
      return;
    }
    
    setState(() {
      chargerStatus = 'charging';
      isProcessing = true;
      energyKwh = 0.0;
      latestStatus = 'Processing...';
    });
    
    try {
      // Send real charging data to backend. _recipientAddress may be null.
      final response = await wsService.sendChargingData(
        deviceId: 'EV_001',
        voltage: voltage,
        current: current,
        powerKw: powerKw,
        energyKwh: energyKwh,
        soc: soc,
        price: 5.0,
        status: chargerStatus,
        recipientAddress: _recipientAddress,
      );
      
      print('✅ Charging session initiated: $response');
      
    } catch (e) {
      setState(() {
        isProcessing = false;
        chargerStatus = 'idle';
      });
      _showErrorDialog('Error', e.toString());
    }
  }

  /// Stop charging session
  void _stopChargingSession() {
    setState(() {
      chargerStatus = 'stopped';
    });
    
    print('⏹️ Charging stopped');
    print('Total energy: $energyKwh kWh');
  }

  /// Show success dialog with explorer link
  void _showSuccessDialog(String title, String message, String explorerUrl) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: SelectableText(message),
        ),
        actions: [
          if (explorerUrl.isNotEmpty)
            TextButton(
              onPressed: () {
                // In production, use url_launcher to open link
                // launchUrl(Uri.parse(explorerUrl));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Explorer: $explorerUrl')),
                );
              },
              child: const Text('View on Explorer'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  /// Show error dialog
  void _showErrorDialog(String title, String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SelectableText(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    updateSubscription.cancel();
    wsService.disconnect();
    _nfcUriSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('🔌 EV Charging Portal'),
        elevation: 0,
        actions: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Center(
              child: Chip(
                label: Text(connectionStatus),
                backgroundColor: isConnected ? Colors.green : Colors.red,
                labelStyle: const TextStyle(color: Colors.white),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          // Real-time Charger Data Card
          _buildChargerDataCard(),
          const SizedBox(height: 16),
          
          // Control Buttons
          _buildControlButtons(),
          const SizedBox(height: 16),
          
          // Payment Status Card
          if (latestTxHash != null || latestStatus != null)
            _buildPaymentStatusCard(),
          const SizedBox(height: 16),
          
          // Transaction History
          if (transactionHistory.isNotEmpty)
            _buildTransactionHistory(),
        ],
      ),
    );
  }

  /// Build charger data display card
  Widget _buildChargerDataCard() {
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '📊 Real-time Charger Data',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            _buildDataRow('Status', chargerStatus.toUpperCase(), Colors.blue),
            _buildDataRow('Voltage', '${voltage.toStringAsFixed(1)} V', Colors.orange),
            _buildDataRow('Current', '${current.toStringAsFixed(1)} A', Colors.orange),
            _buildDataRow('Power', '${powerKw.toStringAsFixed(2)} kW', Colors.red),
            _buildDataRow('Energy', '${energyKwh.toStringAsFixed(3)} kWh', Colors.green),
            _buildDataRow('SOC', '${soc.toStringAsFixed(0)}%', Colors.purple),
          ],
        ),
      ),
    );
  }

  /// Build single data row
  Widget _buildDataRow(String label, String value, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 14)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: color.withOpacity(0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: color),
            ),
            child: Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: color,
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Build control buttons
  Widget _buildControlButtons() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        ElevatedButton.icon(
          onPressed: isProcessing || !isConnected
              ? null
              : chargerStatus == 'idle'
                  ? _startChargingSession
                  : null,
          icon: const Icon(Icons.play_arrow),
          label: const Text('Start Charging'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.green,
            disabledBackgroundColor: Colors.grey,
          ),
        ),
        ElevatedButton.icon(
          onPressed: chargerStatus == 'charging' ? _stopChargingSession : null,
          icon: const Icon(Icons.stop),
          label: const Text('Stop'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.red,
          ),
        ),
      ],
    );
  }

  /// Build payment status card
  Widget _buildPaymentStatusCard() {
    return Card(
      elevation: 2,
      color: latestStatus == 'Confirmed ✅' ? Colors.green[50] : Colors.orange[50],
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '💰 Payment Status',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            SelectableText('Status: $latestStatus'),
            if (latestTxHash != null) ...[
              const SizedBox(height: 8),
              SelectableText(
                'TX: ${latestTxHash!.substring(0, 20)}...',
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              ),
            ],
            if (latestBlockNumber != null)
              SelectableText('Block: $latestBlockNumber'),
          ],
        ),
      ),
    );
  }

  /// Build transaction history list
  Widget _buildTransactionHistory() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '📜 Transaction History',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: transactionHistory.length,
          itemBuilder: (context, index) {
            final tx = transactionHistory[index];
            return Card(
              child: ListTile(
                title: Text('${tx['tx_hash'].toString().substring(0, 20)}...'),
                subtitle: Text(
                  'Block ${tx['block']} • ${tx['amount']} POL • ${tx['gas']} gas',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: Text(
                  '${tx['timestamp'].hour}:${tx['timestamp'].minute}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
