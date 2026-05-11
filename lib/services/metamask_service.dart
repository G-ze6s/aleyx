import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:walletconnect_flutter_v2/walletconnect_flutter_v2.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Chain config
// ─────────────────────────────────────────────────────────────────────────────
class PolygonAmoy {
  static const int chainId = 80002;
  static const String chainIdHex = '0x13882';
  static const String rpcUrl = 'https://rpc-amoy.polygon.technology/';
  static const String namespace = 'eip155:80002';
}

// ─────────────────────────────────────────────────────────────────────────────
// MetaMaskService
// ─────────────────────────────────────────────────────────────────────────────
class MetaMaskService extends ChangeNotifier {
  // ── Singleton ──────────────────────────────────────────────────────────────
  static final MetaMaskService _instance = MetaMaskService._internal();
  factory MetaMaskService() => _instance;
  MetaMaskService._internal();

  // ── State ──────────────────────────────────────────────────────────────────
  Web3App? _web3App;
  SessionData? _session;
  String? _account;
  bool _isInitialized = false;
  bool _isConnecting = false;
  String? _error;
  String? _pendingWcUri; // stored for QR / web fallback display

  /// Resolves the session from ANY path (event, direct future, lifecycle poll).
  Completer<SessionData>? _sessionCompleter;

  // ── Public Getters ─────────────────────────────────────────────────────────
  bool get isConnected => _account != null;
  bool get isConnecting => _isConnecting;
  String? get account => _account;
  String? get error => _error;
  String? get pendingWcUri => _pendingWcUri;

  String get shortAddress {
    if (_account == null || _account!.length < 10) return '';
    return '${_account!.substring(0, 6)}...${_account!.substring(_account!.length - 4)}';
  }

  // ── Initialize ─────────────────────────────────────────────────────────────
  Future<void> init() async {
    if (_isInitialized) return;
    try {
      // ignore: deprecated_member_use
      _web3App = await Web3App.createInstance(
        projectId: '45caf0e0c8dc240a5d5033878b6680a6',
        // Use wss relay — never http
        relayUrl: 'wss://relay.walletconnect.com',
        // ignore: deprecated_member_use
        metadata: const PairingMetadata(
          name: 'Aelyx EV Pay',
          description: 'NFC Tap-to-Pay for EV Charging on Polygon',
          url: 'https://aelyx.app',
          icons: ['https://walletconnect.com/walletconnect-logo.png'],
          redirect: Redirect(
            // MUST exactly match the scheme registered in AndroidManifest.xml
            // and CFBundleURLSchemes in iOS Info.plist
            native: 'aelyx://wc',
            universal: 'https://aelyx.app/wc',
          ),
        ),
      );

      // Primary session resolution path: WalletConnect relay event
      _web3App!.onSessionConnect.subscribe(_onSessionConnect);
      _web3App!.onSessionDelete.subscribe(_onSessionDelete);
      _web3App!.onSessionUpdate.subscribe(_onSessionUpdate);

      // Restore any existing valid session from a previous run
      final existingSessions = _web3App!.sessions.getAll();
      if (existingSessions.isNotEmpty) {
        _session = existingSessions.first;
        _account = _extractAccount(_session!);
        debugPrint('✅ [WC] Restored session: $_account');
        debugPrint('   Chain: ${_session!.namespaces.keys.join(", ")}');
      }

      _isInitialized = true;
      notifyListeners();
    } catch (e) {
      _error = 'Initialization failed: $e';
      debugPrint('❌ [WC] init error: $e');
      notifyListeners();
    }
  }

  // ── Session Event Handlers ─────────────────────────────────────────────────

  void _onSessionConnect(SessionConnect? event) {
    if (event == null) return;
    final session = event.session;
    debugPrint('🎉 [WC] onSessionConnect: ${session.topic}');
    debugPrint('   Peer: ${session.peer.metadata.name}');
    debugPrint('   Accounts: ${session.namespaces.values.map((n) => n.accounts).toList()}');

    _session = session;
    _account = _extractAccount(session);
    _isConnecting = false;
    _error = null;
    _pendingWcUri = null;
    _resolveCompleter(session);
    notifyListeners();
  }

  void _onSessionDelete(SessionDelete? event) {
    debugPrint('🔌 [WC] Session deleted: ${event?.topic}');
    _session = null;
    _account = null;
    _pendingWcUri = null;
    notifyListeners();
  }

  void _onSessionUpdate(SessionUpdate? event) {
    if (event == null || _session == null) return;
    debugPrint('🔄 [WC] Session updated: ${event.topic}');
    // Re-read updated session from store
    final updated = _web3App!.sessions.get(event.topic);
    if (updated != null) {
      _session = updated;
      _account = _extractAccount(updated);
      notifyListeners();
    }
  }

  void _resolveCompleter(SessionData session) {
    if (_sessionCompleter != null && !_sessionCompleter!.isCompleted) {
      debugPrint('✅ [WC] Resolving session completer');
      _sessionCompleter!.complete(session);
    }
  }

  // ── Connect ────────────────────────────────────────────────────────────────
  Future<bool> connect() async {
    if (_web3App == null) await init();
    if (_isConnecting) {
      debugPrint('⚠️ [WC] Already connecting');
      return false;
    }
    if (_account != null) {
      debugPrint('✅ [WC] Already connected: $_account');
      return true;
    }

    _isConnecting = true;
    _error = null;
    _sessionCompleter = Completer<SessionData>();
    notifyListeners();

    try {
      final ConnectResponse resp = await _web3App!.connect(
        requiredNamespaces: {
          'eip155': RequiredNamespace(
            chains: [PolygonAmoy.namespace],
            methods: [
              'eth_sendTransaction',
              'personal_sign',
              'eth_signTypedData',
            ],
            events: ['chainChanged', 'accountsChanged'],
          ),
        },
      );

      final Uri? wcUri = resp.uri;
      if (wcUri == null) throw Exception('WalletConnect URI is null — relay may be down');

      _pendingWcUri = wcUri.toString();
      debugPrint('🔗 [WC] URI generated: $_pendingWcUri');
      notifyListeners();

      resp.session.future.then((session) {
        debugPrint('✅ [WC] resp.session.future resolved');
        _resolveCompleter(session);
      }).catchError((e) {
        debugPrint('⚠️ [WC] resp.session.future error: $e');
      });

      if (kIsWeb) {
        await _launchForWeb(wcUri);
      } else {
        await _launchMetaMaskNative(wcUri);
      }

      debugPrint('⏳ [WC] Awaiting session approval (180s)…');
      _session = await _sessionCompleter!.future.timeout(
        const Duration(seconds: 180),
        onTimeout: () {
          _isConnecting = false;
          _error = 'MetaMask did not respond. Please ensure you approved in MetaMask and return to Aelyx.';
          notifyListeners();
          throw TimeoutException(_error);
        },
      );

      _account = _extractAccount(_session!);
      _isConnecting = false;
      _sessionCompleter = null;
      _pendingWcUri = null;

      debugPrint('✅ [WC] Connected! $_account');
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString().replaceAll('Exception: ', '');
      _isConnecting = false;
      _sessionCompleter = null;
      _pendingWcUri = null;
      debugPrint('❌ [WC] connect() failed: $e');
      notifyListeners();
      return false;
    }
  }

  // ── Lifecycle Resume Handler ───────────────────────────────────────────────
  /// Call this from didChangeAppLifecycleState(AppLifecycleState.resumed).
  /// Handles the case where MetaMask approved but the deep-link redirect
  /// either didn't fire or was absorbed by the OS.
  Future<bool> checkPendingSession() async {
    if (_web3App == null || !_isConnecting) return false;

    debugPrint('🔄 [WC] App resumed — polling for pending session…');

    // Give the WalletConnect relay 1.2s to sync after the app foregrounds
    await Future.delayed(const Duration(milliseconds: 1200));

    // Poll up to 3 times with 800ms delay between attempts
    for (int attempt = 1; attempt <= 3; attempt++) {
      final sessions = _web3App!.sessions.getAll();
      debugPrint('📋 [WC] Poll $attempt/3 — sessions: ${sessions.length}');

      if (sessions.isNotEmpty) {
        final newSession = sessions.first;
        debugPrint('✅ [WC] Found approved session at poll $attempt: ${newSession.topic}');
        _resolveCompleter(newSession);
        return true;
      }

      if (attempt < 3) await Future.delayed(const Duration(milliseconds: 800));
    }

    debugPrint('⚠️ [WC] No session found after polling — user may not have approved yet');
    return false;
  }

  // ── Native Platform Launch ─────────────────────────────────────────────────
  Future<void> _launchMetaMaskNative(Uri wcUri) async {
    final String encodedUri = Uri.encodeComponent(wcUri.toString());

    // Strategy 1: Native deep link metamask://wc?uri=
    // This is often more reliable than Universal Links on many Android skins
    // (avoids the 'half-open bottom sheet' bug).
    final Uri deepLink = Uri.parse('metamask://wc?uri=$encodedUri');
    debugPrint('🦊 [WC] Trying native deep link: $deepLink');
    if (await canLaunchUrl(deepLink)) {
      final launched = await launchUrl(deepLink, mode: LaunchMode.externalApplication);
      if (launched) {
        debugPrint('✅ [WC] Launched via native deep link');
        return;
      }
    }

    // Strategy 2: Universal link (fallback — opens MetaMask's handler)
    final Uri universalLink = Uri.parse(
      'https://metamask.app.link/wc?uri=$encodedUri',
    );

    debugPrint('🦊 [WC] Trying universal link: $universalLink');
    try {
      final launched = await launchUrl(
        universalLink,
        mode: LaunchMode.externalApplication,
      );
      if (launched) {
        debugPrint('✅ [WC] Launched via universal link');
        return;
      }
    } catch (e) {
      debugPrint('⚠️ [WC] Universal link failed: $e');
    }

    // Strategy 3: bare metamask:// (older MetaMask versions)
    final Uri metamaskBase = Uri.parse('metamask://');
    if (await canLaunchUrl(metamaskBase)) {
      debugPrint('⚠️ [WC] Falling back to metamask:// (older MM)');
      await launchUrl(metamaskBase, mode: LaunchMode.externalApplication);
      return;
    }

    // Strategy 4: WC URI directly (some WalletConnect-aware wallets)
    if (await canLaunchUrl(wcUri)) {
      debugPrint('⚠️ [WC] Falling back to raw WC URI');
      await launchUrl(wcUri, mode: LaunchMode.externalApplication);
      return;
    }

    // All failed → throw so the UI can show "install MetaMask"
    throw Exception(
      'MetaMask is not installed. '
      'Please install MetaMask from the Play Store / App Store.',
    );
  }

  // ── Web Platform Launch ────────────────────────────────────────────────────
  Future<void> _launchForWeb(Uri wcUri) async {
    // On Flutter Web we cannot use metamask:// scheme.
    // The WalletConnect URI must be opened in a new browser tab or
    // the user should scan the QR code with MetaMask mobile.
    // We store the URI in _pendingWcUri so the UI can render a QR code.
    //
    // Additionally try to trigger the MetaMask browser extension via
    // the ethereum injected provider (handled in JS interop layer).
    debugPrint('🌐 [WC/Web] WC URI stored for QR display: $wcUri');
    debugPrint('🌐 [WC/Web] Scan the QR code with MetaMask mobile app.');
    // The URI is already stored in _pendingWcUri — the UI should show a QR.
    // For browser extension support, use WalletConnectModal (see web connector).
  }

  // ── Bring MetaMask to front for signing ───────────────────────────────────
  Future<void> _bringMetaMaskToFront() async {
    if (kIsWeb) return; // Web uses injected provider

    // Prefer the peer's redirect metadata (set by MetaMask itself at connection)
    final native = _session?.peer.metadata.redirect?.native;
    final universal = _session?.peer.metadata.redirect?.universal;

    debugPrint('🦊 [WC] Bringing MM to front — native=$native universal=$universal');

    if (universal != null) {
      final uri = Uri.tryParse(universal);
      if (uri != null && await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        await Future.delayed(const Duration(milliseconds: 600));
        return;
      }
    }

    if (native != null) {
      final uri = Uri.tryParse(native);
      if (uri != null && await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        await Future.delayed(const Duration(milliseconds: 600));
        return;
      }
    }

    // Generic fallback
    final fallback = Uri.parse('metamask://');
    if (await canLaunchUrl(fallback)) {
      await launchUrl(fallback, mode: LaunchMode.externalApplication);
    }
  }

  // ── Send Native AMOY (no ERC-20) ──────────────────────────────────────────
  Future<String?> sendAmoy({
    required String toAddress,
    required double amountInAmoy,
  }) async {
    if (_session == null || _account == null) {
      _error = 'Not connected. Please connect MetaMask first.';
      notifyListeners();
      return null;
    }

    try {
      // Use BigInt arithmetic to avoid floating-point precision loss
      final BigInt weiAmount =
          BigInt.from((amountInAmoy * 1e18).round());
      final String hexValue = '0x${weiAmount.toRadixString(16)}';

      final Map<String, dynamic> tx = {
        'from': _account,
        'to': toAddress,
        'value': hexValue,
        'data': '0x',
        'chainId': PolygonAmoy.chainIdHex,
      };

      debugPrint('📤 [WC] Sending tx: $tx');

      // Bring MetaMask to the foreground BEFORE requesting
      await _bringMetaMaskToFront();

      final dynamic result = await _web3App!.request(
        topic: _session!.topic,
        chainId: PolygonAmoy.namespace,
        request: SessionRequestParams(
          method: 'eth_sendTransaction',
          params: [tx],
        ),
      );

      final String txHash = result as String;
      debugPrint('✅ [WC] TX Hash: $txHash');
      return txHash;
    } catch (e) {
      _error = 'Transaction failed: ${e.toString().replaceAll('Exception: ', '')}';
      debugPrint('❌ [WC] sendAmoy error: $e');
      notifyListeners();
      return null;
    }
  }

  // ── Submit signed request (generic) ───────────────────────────────────────
  Future<dynamic> request(String method, List<dynamic> params) async {
    if (_session == null) throw Exception('No active session');
    await _bringMetaMaskToFront();
    return await _web3App!.request(
      topic: _session!.topic,
      chainId: PolygonAmoy.namespace,
      request: SessionRequestParams(method: method, params: params),
    );
  }

  // ── Balance via RPC (no backend needed) ───────────────────────────────────
  Future<double> getBalance() async {
    if (_account == null) return 0.0;
    try {
      final response = await http
          .post(
            Uri.parse(PolygonAmoy.rpcUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'jsonrpc': '2.0',
              'method': 'eth_getBalance',
              'params': [_account, 'latest'],
              'id': 1,
            }),
          )
          .timeout(const Duration(seconds: 10));

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (data['result'] == null) return 0.0;

      final BigInt wei = BigInt.parse(
        (data['result'] as String).replaceFirst('0x', ''),
        radix: 16,
      );
      final double balance = wei.toDouble() / 1e18;
      debugPrint('💰 [WC] Balance: $balance AMOY');
      return balance;
    } catch (e) {
      debugPrint('❌ [WC] getBalance error: $e');
      return 0.0;
    }
  }

  // ── Disconnect ─────────────────────────────────────────────────────────────
  Future<void> disconnect() async {
    if (_session != null && _web3App != null) {
      try {
        await _web3App!.disconnectSession(
          topic: _session!.topic,
          reason: const WalletConnectError(
            code: 6000,
            message: 'User disconnected',
          ),
        );
        debugPrint('🔌 [WC] Disconnected gracefully');
      } catch (e) {
        debugPrint('⚠️ [WC] Disconnect error (non-fatal): $e');
      }
    }
    _session = null;
    _account = null;
    _error = null;
    _isConnecting = false;
    _pendingWcUri = null;
    if (_sessionCompleter != null && !_sessionCompleter!.isCompleted) {
      _sessionCompleter!.completeError(Exception('Disconnected by user'));
    }
    _sessionCompleter = null;
    notifyListeners();
  }

  // ── Helpers ────────────────────────────────────────────────────────────────
  String? _extractAccount(SessionData session) {
    try {
      for (final ns in session.namespaces.values) {
        if (ns.accounts.isNotEmpty) {
          // Format: "eip155:80002:0xABCD..."
          final parts = ns.accounts.first.split(':');
          if (parts.length >= 3) return parts.last;
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _web3App?.onSessionConnect.unsubscribe(_onSessionConnect);
    _web3App?.onSessionDelete.unsubscribe(_onSessionDelete);
    _web3App?.onSessionUpdate.unsubscribe(_onSessionUpdate);
    super.dispose();
  }
}
