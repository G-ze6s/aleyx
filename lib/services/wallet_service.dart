
import 'package:flutter/material.dart';
import 'package:walletconnect_flutter_v2/walletconnect_flutter_v2.dart';
import 'package:url_launcher/url_launcher.dart';

class WalletService extends ChangeNotifier {
  late Web3App _web3App;
  SessionData? _session;
  String? _account;
  
  // Singleton
  static final WalletService _instance = WalletService._internal();
  factory WalletService() => _instance;
  WalletService._internal();

  bool get isConnected => _account != null;
  String? get account => _account;
  SessionData? get session => _session;

  // Initialize WalletConnect
  Future<void> init() async {
    // ignore: deprecated_member_use
    _web3App = await Web3App.createInstance(
      projectId: '45caf0e0c8dc240a5d5033878b6680a6', // Replace with your Project ID from WalletConnect Cloud
      // ignore: deprecated_member_use
      metadata: const PairingMetadata(
        name: 'Aelyx Pay',
        description: 'Crypto Payments via NFC',
        url: 'https://aelyx.com',
        icons: ['https://walletconnect.com/walletconnect-logo.png'],
        redirect: Redirect(
          native: 'aelyx://',
          universal: 'https://pay.myapp.com',
        ),
      ),
    );

    // Check for existing sessions
    final sessions = _web3App.sessions.getAll();
    if (sessions.isNotEmpty) {
      _session = sessions.first;
      _account = NamespaceUtils.getAccount(
        _session!.namespaces.values.first.accounts.first,
      );
      notifyListeners();
    }
  }

  // Connect to Wallet
  Future<void> connect() async {
    try {
      ConnectResponse resp = await _web3App.connect(
        requiredNamespaces: {
          'eip155': const RequiredNamespace(
            chains: ['eip155:1', 'eip155:137'], // Mainnet, Polygon
            methods: [
              'eth_sendTransaction',
              'personal_sign',
            ],
            events: ['chainChanged', 'accountsChanged'],
          ),
        },
      );

      Uri? uri = resp.uri;
      if (uri != null) {
        // Force MetaMask deep link
        final dl = 'metamask://wc?uri=${Uri.encodeComponent(uri.toString())}';
        final deepLink = Uri.parse(dl);

        if (await canLaunchUrl(deepLink)) {
          await launchUrl(deepLink, mode: LaunchMode.externalApplication);
        } else if (await canLaunchUrl(uri)) {
          // Fallback to standard WC link
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        } else {
          print('Could not launch wallet URI: $uri');
        }
      }

      // Wait for session approval
      _session = await resp.session.future;
      _account = NamespaceUtils.getAccount(
        _session!.namespaces.values.first.accounts.first,
      );
      notifyListeners();
    } catch (e) {
      print('Connection error: $e');
      // Handle error (e.g. user rejected)
    }
  }

  // Send Transaction
  Future<String> sendTransaction({
    required String to,
    required String amount, // In ETH/MATIC
    String chainId = 'eip155:1',
  }) async {
    if (_session == null) throw Exception('No active session on $chainId');

    // Convert amount to Wei (simple implementation)
    // For production, use BigInt and proper conversion
    final valueInWei = (double.parse(amount) * 1e18).toStringAsFixed(0);
    
    final transaction = {
      'from': _account,
      'to': to,
      'value': BigInt.parse(valueInWei).toRadixString(16), // Hex value
      'data': '0x', // Empty for simple transfer
    };

    // Launch wallet for approval
    final redirect = _session?.peer.metadata.redirect;
    if (redirect != null) {
      final native = redirect.native;
      final universal = redirect.universal;
      if (native != null && await canLaunchUrl(Uri.parse(native))) {
        await launchUrl(Uri.parse(native), mode: LaunchMode.externalApplication);
      } else if (universal != null && await canLaunchUrl(Uri.parse(universal))) {
        await launchUrl(Uri.parse(universal), mode: LaunchMode.externalApplication);
      }
    }

    final response = await _web3App.request(
        topic: _session!.topic,
        chainId: chainId,
        request: SessionRequestParams(
          method: 'eth_sendTransaction',
          params: [transaction],
        ),
      );
    
    return response as String; // Transaction Hash
  }

  Future<void> disconnect() async {
    if (_session != null) {
      await _web3App.disconnectSession(
        topic: _session!.topic,
        reason: const WalletConnectError(code: 0, message: 'User disconnected'),
      );
      _session = null;
      _account = null;
      notifyListeners();
    }
  }
}
