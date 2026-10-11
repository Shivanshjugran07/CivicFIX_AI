import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';

import 'core/theme/app_colors.dart';
import 'core/theme/app_radius.dart';
import 'core/theme/app_shadows.dart';
import 'core/theme/app_text_styles.dart';
import 'main.dart' show CivicSubtleLeavesPainter, LoginScreen, slideFadeRoute;
import 'widgets/civic_button.dart';
import 'widgets/civic_hero_mascot.dart';
import 'widgets/operational_portal_ui.dart' show isRunningUnderWidgetTest;

/// Asset path for the prerecorded Civic Hero welcome voice greeting
const String kCivicHeroVoiceAsset = 'sounds/civic_hero_welcome.wav';

/// Segment timestamps and subtitles matching the voice greeting:
/// "Welcome to CivicFix AI! Your city, your responsibility.
///  Let's make it cleaner, safer, and smarter. Report, Detect, Resolve!"
class VoiceSubtitleSegment {
  const VoiceSubtitleSegment({
    required this.startMs,
    required this.endMs,
    required this.headline,
    required this.body,
  });

  final int startMs;
  final int endMs;
  final String headline;
  final String body;
}

const List<VoiceSubtitleSegment> kVoiceSubtitles = [
  VoiceSubtitleSegment(
    startMs: 0,
    endMs: 2700,
    headline: 'Welcome to CivicFix AI! 🎙️',
    body: 'A friendly greeting from your Civic Hero.',
  ),
  VoiceSubtitleSegment(
    startMs: 2700,
    endMs: 5400,
    headline: 'Your city, your responsibility.',
    body: 'Civic cleanliness and safety start with us.',
  ),
  VoiceSubtitleSegment(
    startMs: 5400,
    endMs: 8300,
    headline: 'Let\'s make it cleaner, safer, and smarter.',
    body: 'Smart AI detection powered by citizen reporting.',
  ),
  VoiceSubtitleSegment(
    startMs: 8300,
    endMs: 11000,
    headline: 'Report, Detect, Resolve!',
    body: 'Empowering communities to improve cities together.',
  ),
];

/// Animated Civic Hero Welcome Screen
///
/// Flow:
///   Splash Screen -> "Get Started" -> CivicHeroWelcomeScreen -> "Let's Get Started" -> LoginScreen
///
/// Features:
/// - Nature-tech environmental gradient background with drifting ambient leaves
/// - Branding: "CIVICFIX AI", "Welcome to CivicFix AI!", and supportive civic vision
/// - Center: High-impact 3D cartoon male Civic Hero mascot saluting the user
/// - Friendly Voice Greeting: Synchronized welcome voice audio with real-time subtitles
/// - Speaker/Mute Toggle: Immediate control over audio playback
/// - Feature Tagline: "REPORT  •  DETECT  •  RESOLVE"
/// - Bottom: Single primary CTA button "Let's Get Started"
class CivicHeroWelcomeScreen extends StatefulWidget {
  const CivicHeroWelcomeScreen({
    super.key,
    this.autoAnimate,
    this.previewSettled = false,
    this.playVoiceGreeting = true,
    this.isMutedInitially = false,
  });

  /// Whether entrance/idle animations run automatically.
  final bool? autoAnimate;

  /// Preview flag to immediately render settled state without waiting for tickers.
  final bool previewSettled;

  /// Whether the welcome voice greeting should play on screen entrance.
  final bool playVoiceGreeting;

  /// Initial mute state for the voice greeting.
  final bool isMutedInitially;

  @override
  State<CivicHeroWelcomeScreen> createState() => _CivicHeroWelcomeScreenState();
}

class _CivicHeroWelcomeScreenState extends State<CivicHeroWelcomeScreen>
    with TickerProviderStateMixin {
  late final AnimationController _entranceController;
  late final AnimationController _idleController;
  late final AnimationController _ambientController;

  // Staggered Entrance Animations (Total duration: 1400ms)
  late final Animation<double> _brandingFade;
  late final Animation<double> _mascotEntrance;
  late final Animation<double> _mascotSalute;
  late final Animation<double> _bubbleEntrance;
  late final Animation<double> _taglineEntrance;
  late final Animation<double> _ctaEntrance;

  // Audio Playback, Stream Subscriptions & Character Animation State
  AudioPlayer? _audioPlayer;
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<void>? _completeSubscription;
  Timer? _voiceStartTimer;
  bool _hasVoicePlayed = false;
  bool _isVoicePlaying = false;
  late bool _isMuted;
  int _playbackPositionMs = 0;
  CivicHeroPose _currentPose = CivicHeroPose.wave;

  @override
  void initState() {
    super.initState();
    _isMuted = widget.isMutedInitially;

    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );

    _idleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    );

    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 60),
    );

    // Phase 1: Branding Fade & Mascot Entrance (0ms - 630ms)
    _brandingFade = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.00, 0.40, curve: Curves.easeOutCubic),
    );

    _mascotEntrance = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.08, 0.52, curve: Curves.easeOutBack),
    );

    // Phase 2: Salute Accent (490ms - 840ms)
    _mascotSalute = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.35, 0.65, curve: Curves.easeInOutCubic),
    );

    // Phase 3: Message Speech Bubble (700ms - 1050ms)
    _bubbleEntrance = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.50, 0.82, curve: Curves.easeOutBack),
    );

    // Phase 4: Tagline & CTA Button (910ms - 1400ms)
    _taglineEntrance = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.65, 0.92, curve: Curves.easeOutCubic),
    );

    _ctaEntrance = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.72, 1.00, curve: Curves.easeOutCubic),
    );

    final shouldAnimate =
        widget.autoAnimate ??
        (!isRunningUnderWidgetTest() && !widget.previewSettled);

    if (widget.previewSettled) {
      _entranceController.value = 1.0;
    } else if (shouldAnimate) {
      _entranceController.forward().then((_) {
        if (mounted &&
            !MediaQuery.of(context).disableAnimations &&
            !isRunningUnderWidgetTest()) {
          _idleController.repeat(reverse: true);
        }
      });
      if (!isRunningUnderWidgetTest()) {
        _ambientController.repeat();
      }
    } else {
      _entranceController.value = 1.0;
    }

    // Synchronize Voice Audio: Trigger right as the mascot salutes (~650ms)
    final shouldPlayVoice =
        widget.playVoiceGreeting && !_isMuted && shouldAnimate;

    if (shouldPlayVoice) {
      _voiceStartTimer = Timer(const Duration(milliseconds: 650), () {
        if (mounted) {
          _startVoiceGreeting();
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (disableAnimations) {
      _entranceController.value = 1.0;
      if (_idleController.isAnimating) _idleController.stop();
      if (_ambientController.isAnimating) _ambientController.stop();
      _stopVoicePlayback(updateState: false);
    }
  }

  @override
  void dispose() {
    _voiceStartTimer?.cancel();
    _stopVoicePlayback(updateState: false);
    _positionSubscription?.cancel();
    _completeSubscription?.cancel();
    _audioPlayer?.dispose();
    _audioPlayer = null;
    _entranceController.dispose();
    _idleController.dispose();
    _ambientController.dispose();
    super.dispose();
  }

  /// Configures platform-safe audio routing for media/speech loudspeaker playback
  Future<void> _configureAudioContext() async {
    try {
      await _audioPlayer?.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            isSpeakerphoneOn: true,
            stayAwake: false,
            contentType: AndroidContentType.speech,
            usageType: AndroidUsageType.media,
            audioFocus: AndroidAudioFocus.gain,
          ),
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.playback,
            options: const {AVAudioSessionOptions.defaultToSpeaker},
          ),
        ),
      );
    } catch (e) {
      // Non-fatal fallback for platforms without setAudioContext support
      debugPrint('[CivicHeroWelcomeScreen] setAudioContext ignored: $e');
    }
  }

  /// Updates character pose matching the spoken message timestamps
  void _updateMascotPoseForPosition(int posMs) {
    if (!_isVoicePlaying || _isMuted) {
      if (_currentPose != CivicHeroPose.idle) {
        _currentPose = CivicHeroPose.idle;
      }
      return;
    }

    // Sequence mapping:
    // 0 - 2700ms: "Welcome to CivicFix AI!" -> Wave greeting
    // 2700 - 5400ms: "Your city, your responsibility." -> Welcoming open palm
    // 5400 - 8300ms: "Let's make it cleaner, safer, and smarter." -> Confident salute
    // 8300 - 10700ms: "Report, Detect, Resolve!" -> Thumbs-up
    // > 10700ms: Idle standing
    CivicHeroPose newPose;
    if (posMs < 2700) {
      newPose = CivicHeroPose.wave;
    } else if (posMs < 5400) {
      newPose = CivicHeroPose.welcome;
    } else if (posMs < 8300) {
      newPose = CivicHeroPose.salute;
    } else if (posMs < 10700) {
      newPose = CivicHeroPose.thumbsUp;
    } else {
      newPose = CivicHeroPose.idle;
    }

    if (newPose != _currentPose) {
      _currentPose = newPose;
    }
  }

  /// Starts the voice audio greeting with safety checks, clean routing, and subscriptions
  Future<void> _startVoiceGreeting({bool isReplay = false}) async {
    if (_isMuted) return;
    if (_hasVoicePlayed && !isReplay) return;
    _hasVoicePlayed = true;

    // In unit/widget tests or test environment, bypass platform channel audio
    if (isRunningUnderWidgetTest() ||
        (!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST'))) {
      if (mounted) {
        setState(() {
          _isVoicePlaying = true;
          _currentPose = CivicHeroPose.wave;
        });
      }
      return;
    }

    try {
      _audioPlayer ??= AudioPlayer();
      await _configureAudioContext();

      try {
        await _audioPlayer?.setVolume(1.0);
      } catch (_) {}

      _positionSubscription?.cancel();
      _positionSubscription = _audioPlayer?.onPositionChanged.listen((pos) {
        if (!mounted) return;
        setState(() {
          _playbackPositionMs = pos.inMilliseconds;
          _updateMascotPoseForPosition(_playbackPositionMs);
        });
      });

      _completeSubscription?.cancel();
      _completeSubscription = _audioPlayer?.onPlayerComplete.listen((_) {
        if (!mounted) return;
        setState(() {
          _isVoicePlaying = false;
          _playbackPositionMs = kVoiceSubtitles.last.endMs;
          _currentPose = CivicHeroPose.idle;
        });
      });

      if (mounted) {
        setState(() {
          _isVoicePlaying = true;
          _playbackPositionMs = 0;
          _currentPose = CivicHeroPose.wave;
        });
      }

      await _audioPlayer?.play(AssetSource(kCivicHeroVoiceAsset)).catchError((
        e,
      ) {
        debugPrint('[CivicHeroWelcomeScreen] Audio playback ignored: $e');
      });
    } catch (e) {
      debugPrint('[CivicHeroWelcomeScreen] Voice playback exception: $e');
      if (mounted) {
        setState(() {
          _isVoicePlaying = false;
          _currentPose = CivicHeroPose.idle;
        });
      }
    }
  }

  /// Stops voice playback cleanly
  void _stopVoicePlayback({bool updateState = true}) {
    _voiceStartTimer?.cancel();
    if (_isVoicePlaying) {
      _isVoicePlaying = false;
      _currentPose = CivicHeroPose.idle;
      _audioPlayer?.stop();
      if (updateState && mounted) {
        setState(() {});
      }
    }
  }

  /// Toggles mute state with seamless replay capability
  void _toggleMute() {
    setState(() {
      _isMuted = !_isMuted;
      if (_isMuted) {
        _stopVoicePlayback();
      } else {
        _startVoiceGreeting(isReplay: true);
      }
    });
  }

  /// Replays the welcome voice greeting from the start
  void _replayGreeting() {
    setState(() {
      _isMuted = false;
      _stopVoicePlayback(updateState: false);
      _startVoiceGreeting(isReplay: true);
    });
  }

  void _onContinuePressed() {
    _stopVoicePlayback();
    Navigator.of(context).push(slideFadeRoute(const LoginScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final screenHeight = mediaQuery.size.height;
    final screenWidth = mediaQuery.size.width;

    // Responsive mascot sizing: enlarged by ~20-25% on modern mobile viewports (e.g. Motorola Edge 50 Fusion)
    // while scaling gracefully on compact viewports to ensure the CTA button and tagline remain fully visible
    final mascotHeight = screenHeight < 640
        ? (screenHeight * 0.36).clamp(190.0, 222.0)
        : screenHeight < 760
        ? (screenHeight * 0.38).clamp(250.0, 295.0)
        : screenHeight < 860
        ? (screenHeight * 0.40).clamp(315.0, 355.0)
        : (screenHeight * 0.42).clamp(365.0, 415.0);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Environmental nature-tech gradient backdrop
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    const Color(0xFFE5F5E4), // Crisp fresh morning emerald
                    AppColors
                        .background, // Official CivicFix nature cream-green
                    const Color(0xFFE8F6E7), // Soft ground horizon
                  ],
                  stops: const [0.0, 0.45, 1.0],
                ),
              ),
            ),
          ),

          // 2. Faint city & eco horizon illustration layer
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _EcoHorizonPainter()),
            ),
          ),

          // 3. Ambient organic drifting leaves layer
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _ambientController,
                builder: (context, _) {
                  if (mediaQuery.disableAnimations) {
                    return const SizedBox.shrink();
                  }
                  return CustomPaint(
                    painter: CivicSubtleLeavesPainter(
                      progress: _ambientController.value,
                    ),
                  );
                },
              ),
            ),
          ),

          // 4. Main responsive scrollable content
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                      minWidth: constraints.maxWidth,
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: (screenWidth * 0.05).clamp(14.0, 24.0),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          const SizedBox(height: 12),

                          // ================= HEADER & BRANDING =================
                          AnimatedBuilder(
                            animation: _brandingFade,
                            builder: (context, child) {
                              final p = _brandingFade.value;
                              return Opacity(
                                opacity: p.clamp(0.0, 1.0),
                                child: Transform.translate(
                                  offset: Offset(0, (1.0 - p) * -16.0),
                                  child: child,
                                ),
                              );
                            },
                            child: Column(
                              children: [
                                // Top row: Balanced spacing, CIVICFIX AI badge & Mute button
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    // Replay Greeting Button
                                    Semantics(
                                      button: true,
                                      label: 'Replay welcome voice greeting',
                                      child: GestureDetector(
                                        key: const ValueKey(
                                          'civic_hero_voice_replay_btn',
                                        ),
                                        onTap: _replayGreeting,
                                        child: Tooltip(
                                          message: 'Replay voice greeting',
                                          child: Container(
                                            width: 40,
                                            height: 40,
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              shape: BoxShape.circle,
                                              boxShadow: AppShadows.subtle,
                                              border: Border.all(
                                                color: AppColors.border,
                                                width: 1.2,
                                              ),
                                            ),
                                            child: const Icon(
                                              Icons.replay_rounded,
                                              color: AppColors.primary,
                                              size: 20,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    // Logo / Badge pill
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(20),
                                        boxShadow: AppShadows.subtle,
                                        border: Border.all(
                                          color: AppColors.borderSubtle,
                                          width: 1.0,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 22,
                                            height: 22,
                                            decoration: BoxDecoration(
                                              color: AppColors.primary,
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: const Icon(
                                              Icons.eco_rounded,
                                              color: Colors.white,
                                              size: 15,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            'CIVICFIX AI',
                                            style: AppTextStyles.labelLarge
                                                .copyWith(
                                                  color: AppColors.primary,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: 1.4,
                                                  fontSize: 12.5,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    // Speaker / Mute Toggle Button
                                    Semantics(
                                      button: true,
                                      label: _isMuted
                                          ? 'Unmute welcome voice greeting'
                                          : 'Mute welcome voice greeting',
                                      child: GestureDetector(
                                        key: const ValueKey(
                                          'civic_hero_voice_toggle_btn',
                                        ),
                                        onTap: _toggleMute,
                                        child: Tooltip(
                                          message: _isMuted
                                              ? 'Unmute voice'
                                              : 'Mute voice',
                                          child: Container(
                                            width: 40,
                                            height: 40,
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              shape: BoxShape.circle,
                                              boxShadow: AppShadows.subtle,
                                              border: Border.all(
                                                color: _isMuted
                                                    ? AppColors.border
                                                    : AppColors.primary
                                                          .withValues(
                                                            alpha: 0.35,
                                                          ),
                                                width: 1.2,
                                              ),
                                            ),
                                            child: Icon(
                                              _isMuted
                                                  ? Icons.volume_off_rounded
                                                  : Icons.volume_up_rounded,
                                              color: _isMuted
                                                  ? AppColors.textMuted
                                                  : AppColors.primary,
                                              size: 20,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),

                                // Main Heading
                                Text(
                                  'Welcome to CivicFix AI!',
                                  style: AppTextStyles.headingLarge.copyWith(
                                    fontSize: screenWidth < 360 ? 22 : 25,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textPrimary,
                                    letterSpacing: -0.4,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 6),

                                // Supporting Subtitle
                                Text(
                                  'Your city. Your responsibility.\nLet\'s make it cleaner, safer and smarter.',
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    fontSize: 13.5,
                                    height: 1.4,
                                    color: AppColors.textSecondary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 10),

                          // ================= MASCOT & SPEECH BUBBLE =================
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Mascot Speech Bubble & Real-Time Synchronized Subtitles
                              AnimatedBuilder(
                                animation: _bubbleEntrance,
                                builder: (context, child) {
                                  final p = _bubbleEntrance.value;
                                  return Opacity(
                                    opacity: p.clamp(0.0, 1.0),
                                    child: Transform.scale(
                                      scale: 0.85 + 0.15 * p,
                                      alignment: Alignment.bottomCenter,
                                      child: Transform.translate(
                                        offset: Offset(0, (1.0 - p) * 12.0),
                                        child: child,
                                      ),
                                    ),
                                  );
                                },
                                child: _buildMascotSpeechBubble(),
                              ),

                              const SizedBox(height: 10),

                              // 3D Cartoon Male Civic Hero Mascot
                              AnimatedBuilder(
                                animation: Listenable.merge([
                                  _mascotEntrance,
                                  _mascotSalute,
                                  _idleController,
                                ]),
                                builder: (context, _) {
                                  return CivicHeroMascot(
                                    height: mascotHeight,
                                    entranceProgress: _mascotEntrance.value,
                                    saluteProgress: _mascotSalute.value,
                                    idleProgress: _idleController.value,
                                    previewSettled: widget.previewSettled,
                                    pose: widget.previewSettled
                                        ? null
                                        : _currentPose,
                                  );
                                },
                              ),
                            ],
                          ),

                          const SizedBox(height: 12),

                          // ================= TAGLINE & CTA ACTION =================
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Feature Tagline: REPORT • DETECT • RESOLVE
                              AnimatedBuilder(
                                animation: _taglineEntrance,
                                builder: (context, child) {
                                  final p = _taglineEntrance.value;
                                  return Opacity(
                                    opacity: p.clamp(0.0, 1.0),
                                    child: child,
                                  );
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.primaryLight.withValues(
                                      alpha: 0.60,
                                    ),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: AppColors.accentLight.withValues(
                                        alpha: 0.80,
                                      ),
                                      width: 1.0,
                                    ),
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        _buildTaglineWord('REPORT'),
                                        _buildTaglineDot(),
                                        _buildTaglineWord('DETECT'),
                                        _buildTaglineDot(),
                                        _buildTaglineWord('RESOLVE'),
                                      ],
                                    ),
                                  ),
                                ),
                              ),

                              const SizedBox(height: 18),

                              // Primary CTA: "Let's Get Started"
                              AnimatedBuilder(
                                animation: _ctaEntrance,
                                builder: (context, child) {
                                  final p = _ctaEntrance.value;
                                  return Opacity(
                                    opacity: p.clamp(0.0, 1.0),
                                    child: Transform.translate(
                                      offset: Offset(0, (1.0 - p) * 16.0),
                                      child: child,
                                    ),
                                  );
                                },
                                child: CivicButton(
                                  key: const ValueKey(
                                    'civic_hero_get_started_btn',
                                  ),
                                  text: "Let's Get Started",
                                  variant: CivicButtonVariant.primary,
                                  size: CivicButtonSize.large,
                                  fullWidth: true,
                                  onPressed: _onContinuePressed,
                                ),
                              ),

                              const SizedBox(height: 20),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Builds the stylized speech bubble and real-time synchronized subtitles
  Widget _buildMascotSpeechBubble() {
    String headline = 'Hi, Civic Hero! 👋';
    String body = "Let's make our city better together!";
    bool isLiveSubtitle = false;

    if (_isVoicePlaying && !_isMuted) {
      for (final seg in kVoiceSubtitles) {
        if (_playbackPositionMs >= seg.startMs &&
            _playbackPositionMs < seg.endMs) {
          headline = seg.headline;
          body = seg.body;
          isLiveSubtitle = true;
          break;
        }
      }
      if (!isLiveSubtitle && kVoiceSubtitles.isNotEmpty) {
        if (_playbackPositionMs >= kVoiceSubtitles.last.endMs) {
          headline = 'Report, Detect, Resolve!';
          body = "Let's make our city better together!";
        } else {
          headline = kVoiceSubtitles.first.headline;
          body = kVoiceSubtitles.first.body;
          isLiveSubtitle = true;
        }
      }
    }

    return Container(
      constraints: const BoxConstraints(maxWidth: 320),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: AppRadius.allXl,
        boxShadow: AppShadows.card,
        border: Border.all(
          color: isLiveSubtitle
              ? AppColors.primary.withValues(alpha: 0.6)
              : AppColors.border,
          width: 1.2,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: isLiveSubtitle
                        ? AppColors.primary
                        : AppColors.primaryLight,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isLiveSubtitle
                        ? Icons.graphic_eq_rounded
                        : Icons.eco_rounded,
                    size: 14,
                    color: isLiveSubtitle ? Colors.white : AppColors.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  headline,
                  key: const ValueKey('civic_hero_speech_headline'),
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primaryDark,
                    letterSpacing: -0.1,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            body,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
              height: 1.3,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildTaglineWord(String word) {
    return Text(
      word,
      style: const TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
        color: AppColors.primary,
        letterSpacing: 1.2,
      ),
    );
  }

  Widget _buildTaglineDot() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8),
      width: 4,
      height: 4,
      decoration: const BoxDecoration(
        color: AppColors.primaryDark,
        shape: BoxShape.circle,
      ),
    );
  }
}

/// Faint eco-city horizon silhouette in the lower background
class _EcoHorizonPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final w = size.width;
    final h = size.height;

    // Faint subtle road / ground curve at bottom
    final groundPaint = Paint()
      ..color = const Color(0xFF1B7A3E).withValues(alpha: 0.04)
      ..style = PaintingStyle.fill;

    final path = Path();
    path.moveTo(0, h * 0.78);
    path.quadraticBezierTo(w * 0.5, h * 0.72, w, h * 0.80);
    path.lineTo(w, h);
    path.lineTo(0, h);
    path.close();

    canvas.drawPath(path, groundPaint);

    // Subtle sun/dawn radial bloom behind the mascot center
    final glowPaint = Paint()
      ..shader =
          RadialGradient(
            colors: [
              Colors.white.withValues(alpha: 0.75),
              Colors.white.withValues(alpha: 0.0),
            ],
          ).createShader(
            Rect.fromCircle(
              center: Offset(w * 0.5, h * 0.50),
              radius: w * 0.55,
            ),
          );

    canvas.drawCircle(Offset(w * 0.5, h * 0.50), w * 0.55, glowPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
