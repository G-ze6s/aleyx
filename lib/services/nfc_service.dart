import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:nfc_manager/nfc_manager.dart';

class NFCService {
  static final NFCService _instance = NFCService._internal();

  factory NFCService() {
    return _instance;
  }

  NFCService._internal();

  final StreamController<NfcTag> _tagStreamController = StreamController<NfcTag>.broadcast();
  final StreamController<Uri> _uriStreamController = StreamController<Uri>.broadcast();
  
  Stream<NfcTag> get tagStream => _tagStreamController.stream;
  Stream<Uri> get uriStream => _uriStreamController.stream;
  
  bool _isListening = false;

  /// Check if NFC is available on device
  Future<bool> isNFCAvailable() async {
    if (kIsWeb) return false;
    try {
      return await NfcManager.instance.isAvailable();
    } catch (_) {
      return false;
    }
  }

  /// Start listening for NFC tags
  Future<void> startListening() async {
    if (_isListening) return;

    final isAvailable = await isNFCAvailable();
    if (!isAvailable) {
      debugPrint('❌ [NFC] Not available on this device');
      return;
    }

    _isListening = true;
    debugPrint('🔍 [NFC] Listener started');

    try {
      await NfcManager.instance.startSession(
        onDiscovered: (NfcTag tag) async {
          _processNFCTag(tag);
        },
        onError: (dynamic error) async {
          debugPrint('❌ [NFC] Error: $error');
          _isListening = false;
        },
      );
    } catch (e) {
      debugPrint('❌ [NFC] Failed to start session: $e');
      _isListening = false;
    }
  }

  /// Process discovered NFC tag
  void _processNFCTag(NfcTag tag) {
    debugPrint('📱 [NFC] Tag detected');
    _tagStreamController.add(tag);

    // Extract NDEF records
    try {
      final ndef = Ndef.from(tag);
      if (ndef != null && ndef.cachedMessage != null) {
        for (var record in ndef.cachedMessage!.records) {
          debugPrint('📋 [NFC] Record TNF=${record.typeNameFormat.index}, type=${String.fromCharCodes(record.type)}, payload length=${record.payload.length}');
          
          // Method 1: Standard NDEF URI record (TNF=0x01, type='U' / 0x55)
          if (record.typeNameFormat.index == 1 && 
              record.type.length == 1 && record.type[0] == 0x55) {
            
            final payload = record.payload;
            if (payload.length < 2) continue;
            
            final prefixIndex = payload[0];
            final prefixes = [
              '', 'http://www.', 'https://www.', 'http://', 'https://',
              'tel:', 'mailto:', 'ftp://anonymous:anonymous@', 'ftp://ftp.',
              'ftps://', 'sftp://', 'smb://', 'nfs://', 'ftp://', 'dav://',
              'news:', 'telnet://', 'imap:', 'rtsp://', 'urn:', 'pop:',
              'sip:', 'sips:', 'tftp:', 'btspp://', 'btl2cap://', 'btgoep://',
              'tcpobex://', 'irdaobex://', 'file://', 'urn:epc:id:', 'urn:epc:tag:',
              'urn:epc:pat:', 'urn:epc:raw:', 'urn:ota:', 'urn:plc:', 'urn:din:', 'urn:nfc:'
            ];
            
            if (prefixIndex < prefixes.length) {
              final uriString = prefixes[prefixIndex] + String.fromCharCodes(payload.sublist(1));
              debugPrint('🔗 [NFC] URI record: prefix=$prefixIndex, uri=$uriString');
              final uri = Uri.tryParse(uriString);
              if (uri != null) {
                debugPrint('✅ [NFC] URI extracted: $uri');
                _uriStreamController.add(uri);
                return; // Found a valid URI, done
              }
            }
          }
          
          // Method 2: Text record (TNF=0x01, type='T' / 0x54) — some NFC writers 
          // store custom scheme URIs as plain text
          if (record.typeNameFormat.index == 1 && 
              record.type.length == 1 && record.type[0] == 0x54) {
            final payload = record.payload;
            if (payload.length < 3) continue;
            
            // Text record: byte 0 = status (encoding+lang length), then lang, then text
            final langLength = payload[0] & 0x3F;
            final text = String.fromCharCodes(payload.sublist(1 + langLength));
            debugPrint('📝 [NFC] Text record: $text');
            
            // Try parsing as URI (for aelyx://pay?address=...)
            final uri = Uri.tryParse(text);
            if (uri != null && uri.queryParameters.containsKey('address')) {
              debugPrint('✅ [NFC] URI from text: $uri');
              _uriStreamController.add(uri);
              return;
            }
          }
          
          // Method 3: Try raw payload as UTF-8 string (catch-all for external records)
          try {
            final raw = String.fromCharCodes(record.payload);
            if (raw.contains('address=0x')) {
              final uri = Uri.tryParse(raw);
              if (uri != null) {
                debugPrint('✅ [NFC] URI from raw payload: $uri');
                _uriStreamController.add(uri);
                return;
              }
            }
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('⚠️ [NFC] Error parsing tag: $e');
    }
  }

  /// Forward a deep link URI into the NFC stream
  /// This allows OS-level deep links (cold/warm start) to use
  /// the same payment flow as in-app NFC tag detection.
  void forwardDeepLinkUri(Uri uri) {
    debugPrint('🔗 [NFC] Deep link forwarded: $uri');
    _uriStreamController.add(uri);
  }

  /// Stop listening for NFC tags
  void stopListening() {
    if (_isListening) {
      NfcManager.instance.stopSession();
      _isListening = false;
      print('🛑 NFC listener stopped');
    }
  }

  /// Write Payment URL to NFC tag
  Future<bool> writePaymentUrlToTag(NfcTag tag, String paymentUrl) async {
    try {
      final ndef = Ndef.from(tag);
      if (ndef == null || !ndef.isWritable) {
        print('❌ Tag is not writable');
        return false;
      }

      final uriRecord = NdefRecord.createUri(Uri.parse(paymentUrl));
      final message = NdefMessage([uriRecord]);

      await ndef.write(message);
      print('✅ Payment URL written to tag: $paymentUrl');
      return true;
    } catch (e) {
      print('❌ Write error: $e');
      return false;
    }
  }

  void dispose() {
    stopListening();
    _tagStreamController.close();
  }
}

/// Model for NFC payment tag data
class NFCPaymentTag {
  final String recipientAddress;
  final String? amount;
  final String? tokenSymbol;
  final String? chainId;

  NFCPaymentTag({
    required this.recipientAddress,
    this.amount,
    this.tokenSymbol = 'ETH',
    this.chainId = '1', // Ethereum mainnet
  });

  /// Parse URL format: https://pay.myapp.com/send?address=0x...&amount=1.5&token=ETH
  factory NFCPaymentTag.fromUri(Uri uri) {
    return NFCPaymentTag(
      recipientAddress: uri.queryParameters['address'] ?? '',
      amount: uri.queryParameters['amount'],
      tokenSymbol: uri.queryParameters['token'] ?? 'ETH',
      chainId: uri.queryParameters['chain'] ?? '1',
    );
  }

  /// Generate payment URL for NFC tag
  String toPaymentUrl({String domain = 'pay.myapp.com'}) {
    final params = [
      'address=$recipientAddress',
      if (amount != null) 'amount=$amount',
      'token=$tokenSymbol',
      'chain=$chainId',
    ];
    return 'https://$domain/send?${params.join('&')}';
  }

  @override
  String toString() => '''
NFCPaymentTag(
  address: $recipientAddress,
  amount: $amount,
  token: $tokenSymbol,
  chain: $chainId
)''';
}
