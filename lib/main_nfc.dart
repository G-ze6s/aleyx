import 'dart:async';
import 'package:flutter/material.dart';
import 'package:app_links/app_links.dart';
import 'package:provider/provider.dart';
import 'core/theme/app_theme.dart';
import 'services/nfc_service.dart';
import 'services/wallet_service.dart';
import 'services/payment_service.dart';
import 'features/splash/splash_screen.dart';
import 'features/home/home_screen.dart';
import 'features/payment/send_crypto_screen.dart';
import 'features/payment/confirm_transaction_screen.dart';
import 'features/auth/vehicle_config_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Initialize services
  final walletService = WalletService();
  final paymentService = PaymentService();
  final nfcService = NFCService();
  
  await walletService.init();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<WalletService>.value(value: walletService),
        Provider<PaymentService>.value(value: paymentService),
        Provider<NFCService>.value(value: nfcService),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late AppLinks _appLinks;
  late StreamSubscription<Uri> _deeplinkSubscription;
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    _initDeepLinking();
  }

  void _initDeepLinking() {
    _appLinks = AppLinks();

    // Handle deeplink when app is already running
    _deeplinkSubscription = _appLinks.uriLinkStream.listen(
      (uri) {
        _handleDeeplink(uri);
      },
      onError: (err) {
        print('Deeplink error: $err');
      },
    );

    // Handle deeplink when app is cold started
    _appLinks.getInitialLink().then((uri) {
      if (uri != null) {
        _handleDeeplink(uri);
      }
    });
  }

  void _handleDeeplink(Uri uri) {
    print('🔗 Deep link received: $uri');
    
    if (uri.scheme == 'https' && uri.host == 'pay.myapp.com') {
      final address = uri.queryParameters['address'];
      final amount = uri.queryParameters['amount'];

      if (address != null && address.startsWith('0x')) {
        print('💳 Payment request detected');
        print('   Address: $address');
        print('   Amount: $amount');

        // Navigate to send crypto screen using GlobalKey or waiting for context
        // Since we are in main app, we can use a navigator key
        if (_navigatorKey.currentContext != null) {
          _navigatorKey.currentState?.pushNamed(
            '/send',
            arguments: {
              'address': address,
              'amount': amount,
            },
          );
        }
      }
    }
  }

  @override
  void dispose() {
    _deeplinkSubscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'Aelyx - NFC Tap-to-Pay',
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.dark,
      home: const SplashScreen(),
      routes: {
        '/splash': (context) => const SplashScreen(),
        '/vehicle-config': (context) => const VehicleConfigScreen(),
        '/home': (context) => const HomeScreen(),
        '/send': (context) => SendCryptoScreen(
          address: ModalRoute.of(context)?.settings.arguments
              is Map ? (ModalRoute.of(context)?.settings.arguments as Map)['address'] : null,
          amount: ModalRoute.of(context)?.settings.arguments
              is Map ? (ModalRoute.of(context)?.settings.arguments as Map)['amount'] : null,
        ),
        '/confirm': (context) => ConfirmTransactionScreen(
          transactionData: ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>? ?? {},
        ),
      },
    );
  }
}
