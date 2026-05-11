import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

class VideoSplashScreen extends StatefulWidget {
  const VideoSplashScreen({super.key});

  @override
  State<VideoSplashScreen> createState() => _VideoSplashScreenState();
}

class _VideoSplashScreenState extends State<VideoSplashScreen> {
  late VideoPlayerController _controller;
  bool _isVideoReady = false;
  bool _hasError = false;
  bool _hasNavigated = false;

  @override
  void initState() {
    super.initState();
    _initializeVideo();
    // Fallback timeout - skip to next screen if video takes too long
    Future.delayed(const Duration(seconds: 10), () {
      if (mounted && !_hasNavigated && !_isVideoReady) {
        debugPrint('Video timeout - skipping to next screen');
        _navigateToNextScreen();
      }
    });
  }

  Future<void> _initializeVideo() async {
    try {
      debugPrint('🎬 Initializing video: assets/images/proto_logo.mp4');
      // Initialize video from assets/images
      _controller = VideoPlayerController.asset('assets/images/proto_logo.mp4');
      
      await _controller.initialize();
      debugPrint('🎬 Video initialized successfully');
      
      if (mounted) {
        setState(() => _isVideoReady = true);
        
        // Set volume and play video
        await _controller.setVolume(1.0);
        await _controller.setLooping(false);
        await _controller.play();
        debugPrint('🎬 Video playing - duration: ${_controller.value.duration}');
        
        // Listen for video completion
        _controller.addListener(_videoListener);
      }
    } catch (e) {
      debugPrint('❌ Video error: $e');
      // If video fails to load, wait a moment then navigate
      if (mounted) {
        setState(() => _hasError = true);
        await Future.delayed(const Duration(milliseconds: 1000));
        if (mounted) _navigateToNextScreen();
      }
    }
  }

  void _videoListener() {
    if (_controller.value.position >= _controller.value.duration && 
        _controller.value.duration.inMilliseconds > 0) {
      debugPrint('🎬 Video completed');
      _controller.removeListener(_videoListener);
      _navigateToNextScreen();
    }
  }

  void _navigateToNextScreen() {
    if (!mounted || _hasNavigated) return;
    _hasNavigated = true;
    debugPrint('🎬 Navigating to splash screen');
    // Navigate to second splash screen
    Navigator.pushReplacementNamed(context, '/splash');
  }

  @override
  void dispose() {
    try {
      _controller.removeListener(_videoListener);
      _controller.dispose();
    } catch (e) {
      debugPrint('Error disposing video controller: $e');
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      body: _isVideoReady && !_hasError
          ? Center(
              child: AspectRatio(
                aspectRatio: _controller.value.aspectRatio,
                child: VideoPlayer(_controller),
              ),
            )
          : Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      color: Color(0xFFE93B3B),
                      strokeWidth: 2,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _hasError ? 'Loading...' : 'Loading video...',
                    style: const TextStyle(
                      color: Color(0xFF666666),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
