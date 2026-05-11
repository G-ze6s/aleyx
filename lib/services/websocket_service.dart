import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/status.dart' as status;

/// WebSocket service for real-time EV charging data streaming
/// 
/// Connects to backend: ws://backend_ip:8003/ws/charging
/// Sends real charging sensor data and receives payment confirmations
class ChargingWebSocketService {
  late WebSocketChannel channel;
  final String backendUrl;
  
  ChargingWebSocketService({
    required this.backendUrl, // e.g., 'ws://127.0.0.1:8003/ws/charging'
  });

  /// Connect to WebSocket endpoint
  Future<void> connect() async {
    try {
      channel = WebSocketChannel.connect(Uri.parse(backendUrl));
      print('✅ Connected to WebSocket: $backendUrl');
    } catch (e) {
      print('❌ WebSocket Connection Error: $e');
      rethrow;
    }
  }

  /// Disconnect from WebSocket
  void disconnect() {
    channel.sink.close(status.goingAway);
    print('❌ WebSocket Disconnected');
  }

  /// Send real charging data to backend
  /// 
  /// Parameters:
  ///   - deviceId: EV charger device ID (e.g., "EV_001")
  ///   - voltage: Current voltage in volts (e.g., 230.0)
  ///   - current: Current in amperes (e.g., 12.5)
  ///   - powerKw: Power in kilowatts (e.g., 2.88)
  ///   - energyKwh: Energy consumed in kilowatt-hours (e.g., 0.5)
  ///   - soc: State of charge in percentage (e.g., 75.0)
  ///   - price: Price per unit (e.g., 5.0)
  ///   - status: Charging status (e.g., "charging", "completed")
  Future<Map<String, dynamic>> sendChargingData({
    required String deviceId,
    required double voltage,
    required double current,
    required double powerKw,
    required double energyKwh,
    required double soc,
    required double price,
    required String status,
    String? recipientAddress,
  }) async {
    try {
      final chargingData = {
        'type': 'charging_data',
        'device_id': deviceId,
        'voltage': voltage,
        'current': current,
        'power_kw': powerKw,
        'energy_kwh': energyKwh,
        'soc': soc,
        'price': price,
        'status': status,
        if (recipientAddress != null) 'recipient_address': recipientAddress,
      };

      print('📤 Sending charging data to backend: $chargingData');
      channel.sink.add(jsonEncode(chargingData));

      // Wait for payment confirmation response
      final response = await channel.stream.first;
      final confirmationData = jsonDecode(response) as Map<String, dynamic>;

      print('✅ Received response: $confirmationData');
      return confirmationData;
    } catch (e) {
      print('❌ Error sending charging data: $e');
      rethrow;
    }
  }

  /// Send ping for keep-alive
  void sendPing() {
    channel.sink.add(jsonEncode({'type': 'ping'}));
  }

  /// Listen for real-time updates from server
  /// 
  /// Returns a stream of update messages from the backend
  /// 
  /// Example usage:
  /// ```dart
  /// service.listen().listen((update) {
  ///   print('Update: $update');
  ///   if (update['type'] == 'payment_confirmed') {
  ///     // Update UI with transaction hash
  ///   }
  /// });
  /// ```
  Stream<Map<String, dynamic>> listen() {
    return channel.stream.map((message) {
      final data = jsonDecode(message) as Map<String, dynamic>;
      
      switch (data['type']) {
        case 'payment_confirmed':
          print('🎉 Payment Confirmed:');
          print('   TX: ${data['tx_hash']}');
          print('   Block: ${data['block_number']}');
          print('   Amount: ${data['payment_pol']} POL');
          break;
        case 'payment_sent':
          print('📤 Payment Sent (pending confirmation)');
          break;
        case 'charging_update':
          print('📡 Broadcast Update: Device ${data['device_id']}');
          break;
        case 'error':
          print('❌ Server Error: ${data['message']}');
          break;
        case 'pong':
          print('📡 Pong (keep-alive)');
          break;
      }
      
      return data;
    });
  }
}

/// Example Flutter Widget using WebSocket
/// 
/// ```dart
/// import 'package:flutter/material.dart';
/// import 'websocket_service.dart';
/// 
/// class ChargingPage extends StatefulWidget {
///   @override
///   State<ChargingPage> createState() => _ChargingPageState();
/// }
/// 
/// class _ChargingPageState extends State<ChargingPage> {
///   late ChargingWebSocketService wsService;
///   late StreamSubscription<Map<String, dynamic>> subscription;
///   
///   String latestTxHash = '';
///   double voltage = 230.0;
///   double current = 12.5;
///   double powerKw = 2.88;
///   double energyKwh = 0.0;
///   double soc = 75.0;
/// 
///   @override
///   void initState() {
///     super.initState();
///     _initWebSocket();
///   }
/// 
///   Future<void> _initWebSocket() async {
///     wsService = ChargingWebSocketService(
///       backendUrl: 'ws://127.0.0.1:8003/ws/charging',
///     );
///     
///     try {
///       await wsService.connect();
///       _listenForUpdates();
///     } catch (e) {
///       ScaffoldMessenger.of(context).showSnackBar(
///         SnackBar(content: Text('Connection failed: $e')),
///       );
///     }
///   }
/// 
///   void _listenForUpdates() {
///     subscription = wsService.listen().listen((update) {
///       setState(() {
///         if (update['type'] == 'payment_confirmed') {
///           latestTxHash = update['tx_hash'] ?? '';
///         }
///       });
///     });
///   }
/// 
///   Future<void> _sendChargingData() async {
///     try {
///       final response = await wsService.sendChargingData(
///         deviceId: 'EV_001',
///         voltage: voltage,
///         current: current,
///         powerKw: powerKw,
///         energyKwh: energyKwh,
///         soc: soc,
///         price: 5.0,
///         status: 'charging',
///       );
///       
///       _showConfirmationDialog(response);
///     } catch (e) {
///       ScaffoldMessenger.of(context).showSnackBar(
///         SnackBar(content: Text('Error: $e')),
///       );
///     }
///   }
/// 
///   void _showConfirmationDialog(Map<String, dynamic> response) {
///     showDialog(
///       context: context,
///       builder: (context) => AlertDialog(
///         title: const Text('Payment Confirmed ✅'),
///         content: Column(
///           mainAxisSize: MainAxisSize.min,
///           crossAxisAlignment: CrossAxisAlignment.start,
///           children: [
///             Text('TX: ${response['tx_hash']?.substring(0, 20)}...'),
///             Text('Block: ${response['block_number']}'),
///             Text('Amount: ${response['payment_pol']} POL'),
///           ],
///         ),
///         actions: [
///           TextButton(
///             onPressed: () => Navigator.pop(context),
///             child: const Text('OK'),
///           ),
///         ],
///       ),
///     );
///   }
/// 
///   @override
///   void dispose() {
///     subscription.cancel();
///     wsService.disconnect();
///     super.dispose();
///   }
/// 
///   @override
///   Widget build(BuildContext context) {
///     return Scaffold(
///       appBar: AppBar(title: const Text('EV Charging')),
///       body: SingleChildScrollView(
///         child: Padding(
///           padding: const EdgeInsets.all(16.0),
///           child: Column(
///             crossAxisAlignment: CrossAxisAlignment.start,
///             children: [
///               _buildDataDisplay(),
///               const SizedBox(height: 20),
///               _buildInputFields(),
///               const SizedBox(height: 20),
///               ElevatedButton(
///                 onPressed: _sendChargingData,
///                 child: const Text('Send Charging Data & Pay'),
///               ),
///               const SizedBox(height: 20),
///               if (latestTxHash.isNotEmpty)
///                 Card(
///                   child: Padding(
///                     padding: const EdgeInsets.all(12.0),
///                     child: Column(
///                       crossAxisAlignment: CrossAxisAlignment.start,
///                       children: [
///                         const Text('Latest Transaction:'),
///                         SelectableText(latestTxHash),
///                         TextButton(
///                           onPressed: () {
///                             // Open explorer link
///                           },
///                           child: const Text('View on Explorer'),
///                         ),
///                       ],
///                     ),
///                   ),
///                 ),
///             ],
///           ),
///         ),
///       ),
///     );
///   }
/// 
///   Widget _buildDataDisplay() {
///     return Card(
///       child: Padding(
///         padding: const EdgeInsets.all(16.0),
///         child: Column(
///           crossAxisAlignment: CrossAxisAlignment.start,
///           children: [
///             const Text('🔌 Real-time Charger Data:', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
///             const SizedBox(height: 12),
///             _buildDataRow('Voltage:', '$voltage V'),
///             _buildDataRow('Current:', '$current A'),
///             _buildDataRow('Power:', '$powerKw kW'),
///             _buildDataRow('Energy:', '$energyKwh kWh'),
///             _buildDataRow('SOC:', '$soc %'),
///           ],
///         ),
///       ),
///     );
///   }
/// 
///   Widget _buildDataRow(String label, String value) {
///     return Padding(
///       padding: const EdgeInsets.symmetric(vertical: 4.0),
///       child: Row(
///         mainAxisAlignment: MainAxisAlignment.spaceBetween,
///         children: [
///           Text(label),
///           Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
///         ],
///       ),
///     );
///   }
/// 
///   Widget _buildInputFields() {
///     return Column(
///       children: [
///         TextField(
///           decoration: const InputDecoration(labelText: 'Energy (kWh)'),
///           onChanged: (value) => energyKwh = double.tryParse(value) ?? 0.0,
///         ),
///         TextField(
///           decoration: const InputDecoration(labelText: 'Current (A)'),
///           onChanged: (value) => current = double.tryParse(value) ?? 0.0,
///         ),
///       ],
///     );
///   }
/// }
/// ```
