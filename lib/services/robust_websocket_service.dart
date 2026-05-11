import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/status.dart' as status;

/// Production-Grade WebSocket Service with:
/// - Auto-reconnect with exponential backoff
/// - Session resume logic
/// - Connection state management
/// - Heartbeat/ping-pong keep-alive
/// - Message queuing during disconnection
/// 
/// Author: Aelyx Engineering Team
/// Version: 1.0.0

/// Connection states for WebSocket
enum WebSocketState {
  disconnected,
  connecting,
  connected,
  reconnecting,
  failed,
}

/// Configuration for WebSocket behavior
class WebSocketConfig {
  /// Base delay for reconnection attempts (milliseconds)
  final int baseReconnectDelayMs;
  
  /// Maximum delay for reconnection attempts (milliseconds)
  final int maxReconnectDelayMs;
  
  /// Maximum number of reconnection attempts (0 = infinite)
  final int maxReconnectAttempts;
  
  /// Heartbeat interval in seconds
  final int heartbeatIntervalSec;
  
  /// Connection timeout in seconds
  final int connectionTimeoutSec;
  
  /// Whether to queue messages while disconnected
  final bool queueMessages;
  
  /// Maximum messages to queue
  final int maxQueueSize;

  const WebSocketConfig({
    this.baseReconnectDelayMs = 1000,
    this.maxReconnectDelayMs = 30000,
    this.maxReconnectAttempts = 0, // infinite
    this.heartbeatIntervalSec = 30,
    this.connectionTimeoutSec = 10,
    this.queueMessages = true,
    this.maxQueueSize = 100,
  });
}

/// Robust WebSocket service with production-grade reliability
class RobustWebSocketService {
  final String backendUrl;
  final WebSocketConfig config;
  
  WebSocketChannel? _channel;
  StreamSubscription? _subscription;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;
  
  // State management
  WebSocketState _state = WebSocketState.disconnected;
  int _reconnectAttempts = 0;
  DateTime? _lastConnectedAt;
  DateTime? _lastMessageAt;
  String? _lastSessionId;
  
  // Message queue for disconnection periods
  final List<Map<String, dynamic>> _messageQueue = [];
  
  // Stream controllers
  final _stateController = StreamController<WebSocketState>.broadcast();
  final _messageController = StreamController<Map<String, dynamic>>.broadcast();
  final _errorController = StreamController<String>.broadcast();
  
  // Callbacks
  void Function(WebSocketState state)? onStateChange;
  void Function(Map<String, dynamic> message)? onMessage;
  void Function(String error)? onError;
  void Function()? onReconnected;
  
  RobustWebSocketService({
    required this.backendUrl,
    this.config = const WebSocketConfig(),
    this.onStateChange,
    this.onMessage,
    this.onError,
    this.onReconnected,
  });
  
  /// Current connection state
  WebSocketState get state => _state;
  
  /// Whether connected
  bool get isConnected => _state == WebSocketState.connected;
  
  /// Stream of connection state changes
  Stream<WebSocketState> get stateStream => _stateController.stream;
  
  /// Stream of received messages
  Stream<Map<String, dynamic>> get messageStream => _messageController.stream;
  
  /// Stream of errors
  Stream<String> get errorStream => _errorController.stream;
  
  /// Time since last successful connection
  Duration? get connectionDuration => _lastConnectedAt != null 
      ? DateTime.now().difference(_lastConnectedAt!) 
      : null;
  
  /// Connect to WebSocket with automatic retry
  Future<bool> connect() async {
    if (_state == WebSocketState.connected || _state == WebSocketState.connecting) {
      return _state == WebSocketState.connected;
    }
    
    _updateState(WebSocketState.connecting);
    
    try {
      _channel = WebSocketChannel.connect(
        Uri.parse(backendUrl),
      );
      
      // Wait for connection with timeout
      await _channel!.ready.timeout(
        Duration(seconds: config.connectionTimeoutSec),
        onTimeout: () => throw TimeoutException('Connection timeout'),
      );
      
      _setupListeners();
      _startHeartbeat();
      
      _lastConnectedAt = DateTime.now();
      _reconnectAttempts = 0;
      
      _updateState(WebSocketState.connected);
      
      // Flush queued messages
      _flushMessageQueue();
      
      // Notify reconnection if this was a reconnect
      if (_reconnectAttempts > 0) {
        onReconnected?.call();
      }
      
      print('✅ WebSocket connected to $backendUrl');
      return true;
      
    } catch (e) {
      print('❌ WebSocket connection failed: $e');
      _handleConnectionError(e.toString());
      return false;
    }
  }
  
  /// Disconnect gracefully
  void disconnect() {
    _stopHeartbeat();
    _reconnectTimer?.cancel();
    _subscription?.cancel();
    
    try {
      _channel?.sink.close(status.goingAway);
    } catch (_) {}
    
    _channel = null;
    _updateState(WebSocketState.disconnected);
    
    print('🔌 WebSocket disconnected');
  }
  
  /// Send message to server
  Future<bool> send(Map<String, dynamic> message) async {
    if (_state != WebSocketState.connected) {
      if (config.queueMessages && _messageQueue.length < config.maxQueueSize) {
        _messageQueue.add(message);
        print('📦 Message queued (offline): ${message['type']}');
        return false;
      }
      return false;
    }
    
    try {
      _channel?.sink.add(jsonEncode(message));
      _lastMessageAt = DateTime.now();
      return true;
    } catch (e) {
      print('❌ Failed to send message: $e');
      return false;
    }
  }
  
  /// Send ping for keep-alive
  void sendPing() {
    send({'type': 'ping', 'timestamp': DateTime.now().toIso8601String()});
  }
  
  /// Resume session after reconnection
  Future<void> resumeSession(String sessionId) async {
    _lastSessionId = sessionId;
    await send({
      'type': 'session_resume',
      'session_id': sessionId,
      'last_message_at': _lastMessageAt?.toIso8601String(),
    });
  }
  
  // Private methods
  
  void _setupListeners() {
    _subscription?.cancel();
    _subscription = _channel!.stream.listen(
      _handleMessage,
      onDone: _handleDisconnection,
      onError: (error) => _handleConnectionError(error.toString()),
      cancelOnError: false,
    );
  }
  
  void _handleMessage(dynamic rawMessage) {
    try {
      final message = jsonDecode(rawMessage as String) as Map<String, dynamic>;
      _lastMessageAt = DateTime.now();
      
      // Handle internal messages
      switch (message['type']) {
        case 'pong':
          // Heartbeat response - connection is alive
          break;
        case 'session_resumed':
          print('✅ Session resumed: ${message['session_id']}');
          break;
        case 'error':
          _errorController.add(message['message'] ?? 'Unknown error');
          onError?.call(message['message'] ?? 'Unknown error');
          break;
        default:
          // Forward to listeners
          _messageController.add(message);
          onMessage?.call(message);
      }
      
      // Log message type
      print('📩 WS Received: ${message['type']}');
      
    } catch (e) {
      print('⚠️ Failed to parse message: $e');
    }
  }
  
  void _handleDisconnection() {
    print('⚠️ WebSocket disconnected');
    _stopHeartbeat();
    _updateState(WebSocketState.reconnecting);
    _scheduleReconnect();
  }
  
  void _handleConnectionError(String error) {
    print('❌ WebSocket error: $error');
    _errorController.add(error);
    onError?.call(error);
    
    if (_state == WebSocketState.connected) {
      _updateState(WebSocketState.reconnecting);
      _scheduleReconnect();
    } else {
      // Connection attempt failed
      _scheduleReconnect();
    }
  }
  
  void _scheduleReconnect() {
    if (config.maxReconnectAttempts > 0 && 
        _reconnectAttempts >= config.maxReconnectAttempts) {
      _updateState(WebSocketState.failed);
      _errorController.add('Max reconnection attempts reached');
      return;
    }
    
    _reconnectTimer?.cancel();
    
    // Calculate delay with exponential backoff + jitter
    final delay = _calculateBackoffDelay();
    
    print('⏳ Reconnecting in ${delay.inMilliseconds}ms (attempt ${_reconnectAttempts + 1})');
    
    _reconnectTimer = Timer(delay, () {
      _reconnectAttempts++;
      connect().then((success) {
        if (success && _lastSessionId != null) {
          resumeSession(_lastSessionId!);
        }
      });
    });
  }
  
  Duration _calculateBackoffDelay() {
    // Exponential backoff: base * 2^attempts
    final exponentialDelay = config.baseReconnectDelayMs * pow(2, _reconnectAttempts);
    
    // Cap at max delay
    final cappedDelay = min(exponentialDelay, config.maxReconnectDelayMs);
    
    // Add jitter (±20%)
    final jitter = cappedDelay * 0.2;
    final random = Random();
    final jitteredDelay = cappedDelay + (random.nextDouble() * jitter * 2 - jitter);
    
    return Duration(milliseconds: jitteredDelay.toInt());
  }
  
  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(
      Duration(seconds: config.heartbeatIntervalSec),
      (_) => sendPing(),
    );
  }
  
  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }
  
  void _flushMessageQueue() {
    if (_messageQueue.isEmpty) return;
    
    print('📤 Flushing ${_messageQueue.length} queued messages');
    
    for (final message in _messageQueue) {
      send(message);
    }
    _messageQueue.clear();
  }
  
  void _updateState(WebSocketState newState) {
    if (_state == newState) return;
    
    final oldState = _state;
    _state = newState;
    
    _stateController.add(newState);
    onStateChange?.call(newState);
    
    print('🔄 WebSocket state: $oldState → $newState');
  }
  
  /// Dispose all resources
  void dispose() {
    disconnect();
    _stateController.close();
    _messageController.close();
    _errorController.close();
  }
}


/// Singleton wrapper for app-wide WebSocket access
class WebSocketManager {
  static WebSocketManager? _instance;
  static WebSocketManager get instance => _instance ??= WebSocketManager._();
  
  WebSocketManager._();
  
  RobustWebSocketService? _service;
  
  RobustWebSocketService get service {
    if (_service == null) {
      throw StateError('WebSocketManager not initialized. Call initialize() first.');
    }
    return _service!;
  }
  
  bool get isInitialized => _service != null;
  
  void initialize({
    required String backendUrl,
    WebSocketConfig config = const WebSocketConfig(),
    void Function(WebSocketState)? onStateChange,
    void Function(Map<String, dynamic>)? onMessage,
    void Function(String)? onError,
    void Function()? onReconnected,
  }) {
    _service?.dispose();
    _service = RobustWebSocketService(
      backendUrl: backendUrl,
      config: config,
      onStateChange: onStateChange,
      onMessage: onMessage,
      onError: onError,
      onReconnected: onReconnected,
    );
  }
  
  Future<bool> connect() => service.connect();
  
  void disconnect() => service.disconnect();
  
  Future<bool> send(Map<String, dynamic> message) => service.send(message);
  
  void dispose() {
    _service?.dispose();
    _service = null;
    _instance = null;
  }
}
