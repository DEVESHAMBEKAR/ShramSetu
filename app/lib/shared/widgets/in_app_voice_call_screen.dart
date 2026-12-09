import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/models/voice_call_models.dart';
import '../../core/services/in_app_voice_call_service.dart';
import '../../core/theme/app_colors.dart';

/// Full-screen WhatsApp-style In-App Internet Data Voice Call interface.
/// Supports both outgoing ringing/connected calls and incoming call pickup/decline.
class InAppVoiceCallScreen extends StatefulWidget {
  const InAppVoiceCallScreen({super.key});

  @override
  State<InAppVoiceCallScreen> createState() => _InAppVoiceCallScreenState();
}

class _InAppVoiceCallScreenState extends State<InAppVoiceCallScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  Timer? _autoCloseTimer;
  bool _popped = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    InAppVoiceCallService.instance.activeCallNotifier.addListener(_onCallChanged);
  }

  @override
  void dispose() {
    _autoCloseTimer?.cancel();
    InAppVoiceCallService.instance.activeCallNotifier.removeListener(_onCallChanged);
    _pulseController.dispose();
    super.dispose();
  }

  void _onCallChanged() {
    final session = InAppVoiceCallService.instance.activeCallNotifier.value;
    if (session == null || session.status.isTerminal) {
      if (_pulseController.isAnimating) {
        _pulseController.stop();
      }
      _autoCloseTimer?.cancel();
      _autoCloseTimer = Timer(const Duration(milliseconds: 1200), _closeSafely);
    }
  }

  void _closeSafely() {
    if (!mounted || _popped) return;
    _popped = true;
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VoiceCallSession?>(
      valueListenable: InAppVoiceCallService.instance.activeCallNotifier,
      builder: (context, session, _) {
        final canPopNow = session == null || session.status.isTerminal;
        return PopScope(
          canPop: canPopNow,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && !canPopNow) {
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                const SnackBar(content: Text('Tap End Call to finish your internet voice call.')),
              );
            }
          },
          child: Scaffold(
            body: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF07192B),
                    Color(0xFF0D2D4D),
                    Color(0xFF082032),
                  ],
                ),
              ),
              child: SafeArea(
                child: Builder(
                  builder: (context) {
                if (session == null) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Call session closed',
                          style: TextStyle(color: Colors.white, fontSize: 16),
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton(
                          onPressed: _closeSafely,
                          child: const Text('Return to Order'),
                        ),
                      ],
                    ),
                  );
                }

                final remoteRenderer =
                    InAppVoiceCallService.instance.currentTransport?.buildRemoteAudioRendererWidget();
                final isIncomingRing =
                    !session.isOutgoing && session.status == VoiceCallStatus.ringing;
                final initial = session.counterpartName.trim().isNotEmpty
                    ? session.counterpartName.trim()[0].toUpperCase()
                    : 'S';

                return LayoutBuilder(
                  builder: (context, constraints) {
                    return SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: constraints.maxHeight),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              if (remoteRenderer != null)
                                KeyedSubtree(
                                  key: ValueKey('remote_audio_${session.callId}'),
                                  child: remoteRenderer,
                                ),

                              // Top security / order bar
                              Column(
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(
                                        Icons.lock_outline,
                                        size: 14,
                                        color: Color(0xFF6EE7B7),
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          'SHRAMSETU DATA VOICE CALL',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white.withValues(alpha: 0.85),
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 1.0,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      _PillBadge(
                                        icon: Icons.wifi_calling_3,
                                        label: 'Using Internet Data • No SIM Cost',
                                        bg: Colors.white.withValues(alpha: 0.12),
                                        fg: const Color(0xFFA7F3D0),
                                      ),
                                      _PillBadge(
                                        icon: Icons.receipt_long,
                                        label: session.orderCode,
                                        bg: AppColors.terracottaSaffron.withValues(alpha: 0.25),
                                        fg: const Color(0xFFFED7AA),
                                      ),
                                    ],
                                  ),
                                ],
                              ),

                              const SizedBox(height: 24),

                              // Center counterpart avatar + live ring/timer
                              Column(
                                children: [
                                  AnimatedBuilder(
                                    animation: _pulseController,
                                    builder: (context, child) {
                                      final scale = session.status == VoiceCallStatus.ringing
                                          ? 1.0 + (_pulseController.value * 0.14)
                                          : 1.0 + (_pulseController.value * 0.04);
                                      return Transform.scale(
                                        scale: scale,
                                        child: Container(
                                          width: 132,
                                          height: 132,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: session.status == VoiceCallStatus.connected
                                                ? const Color(0xFF059669).withValues(alpha: 0.22)
                                                : Colors.white.withValues(alpha: 0.08),
                                            border: Border.all(
                                              color: session.status == VoiceCallStatus.connected
                                                  ? const Color(0xFF10B981)
                                                  : Colors.white.withValues(alpha: 0.28),
                                              width: 2.5,
                                            ),
                                          ),
                                          child: Center(
                                            child: CircleAvatar(
                                              radius: 50,
                                              backgroundColor: const Color(0xFF134E4A),
                                              child: Text(
                                                initial,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 40,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                  const SizedBox(height: 22),
                                  Text(
                                    session.counterpartName,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 26,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '${session.counterpartRole.displayLabel} • ${session.serviceName}',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.72),
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: session.status == VoiceCallStatus.connected
                                          ? const Color(0xFF059669).withValues(alpha: 0.25)
                                          : Colors.white.withValues(alpha: 0.10),
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                    child: Text(
                                      session.status == VoiceCallStatus.connected
                                          ? '${session.formattedDuration}  •  HD Data Audio'
                                          : (isIncomingRing
                                              ? 'Incoming ShramSetu Data Call...'
                                              : (session.endReason?.isNotEmpty == true &&
                                                      session.status.isTerminal
                                                  ? '${session.status.displayLabel} (${session.endReason})'
                                                  : session.status.displayLabel)),
                                      style: TextStyle(
                                        color: session.status == VoiceCallStatus.connected
                                            ? const Color(0xFF6EE7B7)
                                            : Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                  ),
                                ],
                              ),

                              const SizedBox(height: 28),

                              // Bottom WhatsApp-style call action buttons
                              if (session.status.isTerminal)
                                SizedBox(
                                  width: 200,
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.white,
                                      foregroundColor: AppColors.primary,
                                      padding: const EdgeInsets.symmetric(vertical: 14),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(28),
                                      ),
                                    ),
                                    onPressed: _closeSafely,
                                    icon: const Icon(Icons.arrow_back),
                                    label: const Text(
                                      'Back to Booking',
                                      style: TextStyle(fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                )
                              else if (isIncomingRing)
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                  children: [
                                    _CircleCallButton(
                                      icon: Icons.call_end,
                                      label: 'Decline',
                                      background: const Color(0xFFDC2626),
                                      onTap: () =>
                                          InAppVoiceCallService.instance.declineIncomingCall(),
                                    ),
                                    _CircleCallButton(
                                      icon: Icons.call,
                                      label: 'Accept',
                                      background: const Color(0xFF16A34A),
                                      onTap: () =>
                                          InAppVoiceCallService.instance.acceptIncomingCall(),
                                    ),
                                  ],
                                )
                              else
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 14,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(28),
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.14),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: _CircleCallButton(
                                          icon: session.isSpeakerOn
                                              ? Icons.volume_up
                                              : Icons.hearing,
                                          label: session.isSpeakerOn ? 'Speaker On' : 'Speaker',
                                          background: session.isSpeakerOn
                                              ? Colors.white
                                              : Colors.white.withValues(alpha: 0.14),
                                          iconColor: session.isSpeakerOn
                                              ? AppColors.primary
                                              : Colors.white,
                                          onTap: () =>
                                              InAppVoiceCallService.instance.toggleSpeaker(),
                                        ),
                                      ),
                                      Expanded(
                                        child: _CircleCallButton(
                                          icon: session.isMuted ? Icons.mic_off : Icons.mic,
                                          label: session.isMuted ? 'Unmute' : 'Mute',
                                          background: session.isMuted
                                              ? Colors.white
                                              : Colors.white.withValues(alpha: 0.14),
                                          iconColor: session.isMuted
                                              ? AppColors.primary
                                              : Colors.white,
                                          onTap: () =>
                                              InAppVoiceCallService.instance.toggleMute(),
                                        ),
                                      ),
                                      Expanded(
                                        child: _CircleCallButton(
                                          icon: Icons.call_end,
                                          label: 'End Call',
                                          background: const Color(0xFFDC2626),
                                          onTap: () =>
                                              InAppVoiceCallService.instance.endCall(),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PillBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color bg;
  final Color fg;

  const _PillBadge({
    required this.icon,
    required this.label,
    required this.bg,
    required this.fg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _CircleCallButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color background;
  final Color iconColor;
  final VoidCallback onTap;

  const _CircleCallButton({
    required this.icon,
    required this.label,
    required this.background,
    this.iconColor = Colors.white,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: background,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.22),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Icon(icon, color: iconColor, size: 24),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.9),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
