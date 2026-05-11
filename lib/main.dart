import 'dart:async';
import 'package:flutter/material.dart';
import 'package:app_links/app_links.dart';
import 'package:provider/provider.dart';
import 'services/backend_service.dart';
import 'services/nfc_service.dart';
import 'services/payment_service.dart';
import 'services/p2p_service.dart';
import 'features/splash/video_splash_screen.dart';
import 'features/splash/splash_screen.dart';
import 'features/auth/vehicle_config_screen.dart';
import 'features/auth/user_type_screen.dart';
import 'features/auth/login_screen.dart';
import 'features/home/home_screen.dart';
import 'features/renter/renter_home_screen.dart';
import 'features/map/enhanced_map_screen.dart';
import 'features/payment/send_crypto_screen.dart';
import 'features/payment/confirm_transaction_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final backendService = BackendService();
  final nfcService = NFCService();
  final paymentService = PaymentService();
  final p2pService = P2PService();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<BackendService>.value(value: backendService),
        ChangeNotifierProxyProvider<BackendService, PaymentService>(
          create: (_) => paymentService,
          update: (_, backend, payment) => payment!..update(backend),
        ),
        Provider<NFCService>.value(value: nfcService),
        ChangeNotifierProvider<P2PService>.value(value: p2pService),
      ],
      child: const AelyxApp(),
    ),
  );
}

class AelyxApp extends StatefulWidget {
  const AelyxApp({super.key});

  @override
  State<AelyxApp> createState() => _AelyxAppState();
}

class _AelyxAppState extends State<AelyxApp> with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late AppLinks _appLinks;
  StreamSubscription<Uri>? _deeplinkSub;

  @override
  void initState() {
    super.initState();
    // Register lifecycle observer at the root level so it fires regardless
    // of which screen is currently shown (critical for MetaMask redirect).
    WidgetsBinding.instance.addObserver(this);
    _initDeepLinks();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _deeplinkSub?.cancel();
    super.dispose();
  }

  // ── App Lifecycle ──────────────────────────────────────────────────────────
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      debugPrint('📱 [Lifecycle] App resumed');
      // No wallet session polling needed — backend handles payments
    }
  }

  // ── Deep Link Handling ─────────────────────────────────────────────────────
  void _initDeepLinks() {
    _appLinks = AppLinks();

    // Warm start: app already running, receives a new link
    _deeplinkSub = _appLinks.uriLinkStream.listen(
      (uri) {
        debugPrint('🔗 [DeepLink] Warm: $uri');
        _handleDeepLink(uri);
      },
      onError: (err) => debugPrint('❌ [DeepLink] Stream error: $err'),
    );

    // Cold start: app launched by a link
    _appLinks.getInitialLink().then((uri) {
      if (uri != null) {
        debugPrint('🔗 [DeepLink] Cold: $uri');
        _handleDeepLink(uri);
      }
    }).catchError((err) {
      debugPrint('❌ [DeepLink] Initial link error: $err');
      return null;
    });
  }

  void _handleDeepLink(Uri uri) {
    debugPrint('🔗 [DeepLink] Handling: $uri');

    // NFC Payment: aelyx://pay?address=0x... or https://aelyx.app/pay?address=0x...
    final address = uri.queryParameters['address'];
    if (address != null && address.startsWith('0x') && address.length == 42) {
      debugPrint('⚡ [DeepLink] NFC Pay → forwarding to NFC service stream');
      
      // Forward to NFCService uri stream → HomeScreen listener picks it up and auto-pays
      final nfcService = NFCService();
      nfcService.forwardDeepLinkUri(uri);
      
      // Ensure we're on the home screen
      _navigatorKey.currentState?.pushNamedAndRemoveUntil('/home', (route) => false);
    }
  }

  // ── Build ──────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'Aelyx — EV Charging',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0A0A0A),
        colorScheme: ColorScheme.dark(
          primary: const Color(0xFFE93B3B),
          secondary: const Color(0xFF1A1A1A),
          surface: const Color(0xFF141414),
          error: const Color(0xFFFF4444),
        ),
        fontFamily: 'Roboto',
      ),
      initialRoute: '/',
      routes: {
        '/': (context) => const VideoSplashScreen(),
        '/splash': (context) => const SplashScreen(),
        '/login': (context) => const LoginScreen(),
        '/user-type': (context) => const UserTypeScreen(),
        '/vehicle-config': (context) => const VehicleConfigScreen(),
        '/home': (context) => const HomeScreen(),
        '/renter-home': (context) => const RenterHomeScreen(),
        '/p2p-map': (context) => const EnhancedMapScreen(),
        '/send': (context) => SendCryptoScreen(
              address: (ModalRoute.of(context)?.settings.arguments
                      as Map?)?['address'] as String?,
              amount: (ModalRoute.of(context)?.settings.arguments
                      as Map?)?['amount'] as String?,
            ),
        '/confirm': (context) {
          final args = ModalRoute.of(context)?.settings.arguments as Map?;
          return ConfirmTransactionScreen(
            transactionData: (args?['data'] as Map<String, dynamic>?) ?? {},
            autoPay: args?['autoPay'] as bool? ?? false,
          );
        },
      },
    );
  }
}
