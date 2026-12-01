import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthChangeEvent, AuthState;
import '../../core/config/dependency_injection.dart';
import '../../core/services/auth_identity_service.dart';
import '../../core/services/local_storage_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_radius.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/phone_number_util.dart';
import 'google_sign_in_button.dart';

enum ContactChannelKind { email, phone }

/// Inline primary-identity field (Email or 10-digit Mobile) with integrated OTP verification
/// and verified status badge so both Email and Phone remain primary & verified.
class VerifiedContactField extends StatefulWidget {
  final ContactChannelKind kind;
  final TextEditingController controller;
  final String userId;
  final String role;
  final bool isVerified;
  final bool enabled;
  final String labelText;
  final String hintText;
  final String? linkedPhone;
  final ValueChanged<String> onVerifiedChanged;
  final String? Function(String?)? validator;

  const VerifiedContactField({
    super.key,
    required this.kind,
    required this.controller,
    required this.userId,
    required this.role,
    required this.isVerified,
    required this.onVerifiedChanged,
    this.enabled = true,
    required this.labelText,
    required this.hintText,
    this.linkedPhone,
    this.validator,
  });

  @override
  State<VerifiedContactField> createState() => _VerifiedContactFieldState();
}

class _VerifiedContactFieldState extends State<VerifiedContactField> {
  final TextEditingController _otpCtrl = TextEditingController();
  Timer? _cooldownTimer;
  int _cooldownSeconds = 0;
  bool _isSending = false;
  bool _isVerifying = false;
  bool _isGoogleVerifying = false;
  bool _isResolvingOAuthCallback = false;
  bool _isCheckingLink = false;
  bool _otpSent = false;
  bool _linkSent = false;
  bool _rateLimited = false;
  String? _statusMessage;
  String? _errorMessage;
  StreamSubscription<AuthState>? _authSub;

  @override
  void initState() {
    super.initState();
    if (widget.kind == ContactChannelKind.email) {
      _authSub = DI.authRepo.authStateChanges.listen((state) {
        if (state.event == AuthChangeEvent.signedIn || state.session != null) {
          final pendingLinkId =
              (LocalStorageService.getString('pending_google_link_user_id') ?? '').trim();
          if (_isGoogleVerifying ||
              (pendingLinkId.isNotEmpty && pendingLinkId == widget.userId.trim())) {
            _completeGoogleEmailVerification();
          }
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant VerifiedContactField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isVerified && widget.isVerified) {
      _cooldownTimer?.cancel();
      _cooldownSeconds = 0;
      _otpSent = false;
      _linkSent = false;
      _rateLimited = false;
      _errorMessage = null;
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _cooldownTimer?.cancel();
    _otpCtrl.dispose();
    super.dispose();
  }

  void _startCooldown(int seconds) {
    _cooldownTimer?.cancel();
    setState(() => _cooldownSeconds = seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _cooldownSeconds = 0);
      } else {
        setState(() => _cooldownSeconds -= 1);
      }
    });
  }

  Future<void> _sendOtp() async {
    if (_cooldownSeconds > 0 || _isSending) return;
    final rawVal = widget.controller.text.trim();
    setState(() {
      _errorMessage = null;
      _statusMessage = null;
      _rateLimited = false;
      _isSending = true;
    });

    try {
      if (widget.kind == ContactChannelKind.email) {
        final cleanEmail = rawVal.toLowerCase();
        if (!RegExp(r'^[\w\.-]+@[\w-]+\.\w{2,}$').hasMatch(cleanEmail)) {
          throw Exception('Enter a valid email address first.');
        }
        await AuthIdentityService.instance.ensureEmailAvailableForUser(
          email: cleanEmail,
          currentUserId: widget.userId,
          expectedRole: widget.role,
          currentPhone: widget.linkedPhone,
        );
        if (widget.userId.isNotEmpty) {
          final existingStatus =
              await DI.userRepo.getIdentityVerificationStatus(widget.userId);
          if (existingStatus.emailVerified &&
              existingStatus.hasRealEmail &&
              (existingStatus.email ?? '').trim().toLowerCase() == cleanEmail) {
            if (!mounted) return;
            widget.onVerifiedChanged(cleanEmail);
            setState(() {
              _otpSent = false;
              _linkSent = false;
              _rateLimited = false;
              _statusMessage = 'Email $cleanEmail is already verified.';
            });
            return;
          }
        }
        final res = await DI.authRepo.sendEmailVerificationOtp(cleanEmail);
        if (!mounted) return;
        if (res.alreadyVerified) {
          await DI.userRepo.markEmailVerified(
            userId: widget.userId,
            email: cleanEmail,
          );
          widget.onVerifiedChanged(cleanEmail);
          setState(() {
            _otpSent = false;
            _rateLimited = false;
            _statusMessage = res.message ?? 'Verified via Google Account.';
          });
          return;
        }
        if (res.rateLimited) {
          setState(() {
            _otpSent = false;
            _linkSent = false;
            _rateLimited = true;
            _statusMessage = res.message ??
                'Email OTP limit reached for this hour. Verify instantly with Google below!';
          });
          _startCooldown(120);
          return;
        }
        if (res.linkSent) {
          setState(() {
            _otpSent = false;
            _linkSent = true;
            _rateLimited = false;
            _statusMessage = res.message ??
                'Verification link sent to $cleanEmail. Click the link in your inbox, then confirm below.';
          });
          _startCooldown(45);
          return;
        }
        setState(() {
          _otpSent = res.sent;
          _linkSent = false;
          _rateLimited = false;
          _statusMessage = res.message ?? 'Verification code sent to $cleanEmail.';
        });
        if (res.sent) {
          _startCooldown(60);
        }
      } else {
        final cleanPhone = PhoneNumberUtil.cleanIndianPhone(rawVal);
        if (cleanPhone.length != 10) {
          throw Exception('Enter a valid 10-digit Indian mobile number.');
        }
        await AuthIdentityService.instance.ensurePhoneAvailableForUser(
          phone: cleanPhone,
          currentUserId: widget.userId,
          expectedRole: widget.role,
        );
        await DI.authRepo.sendLinkPhoneOtp(cleanPhone);
        if (!mounted) return;
        setState(() {
          _otpSent = true;
          _statusMessage = '6-digit SMS OTP sent to +91 $cleanPhone.';
        });
        _startCooldown(45);
      }
    } catch (e) {
      if (mounted) {
        final msg = e.toString().replaceAll('Exception: ', '');
        final isRateLimitErr = widget.kind == ContactChannelKind.email &&
            (msg.toLowerCase().contains('rate limit') || msg.contains('429'));
        setState(() {
          if (isRateLimitErr) {
            _rateLimited = true;
            _errorMessage = null;
            _statusMessage =
                'Email OTP limit reached for this hour. Verify instantly with Google below!';
          } else {
            _errorMessage = msg;
          }
        });
        if (isRateLimitErr) {
          _startCooldown(120);
        }
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<void> _confirmEmailLink() async {
    if (_isCheckingLink || widget.kind != ContactChannelKind.email) return;
    final cleanEmail = widget.controller.text.trim().toLowerCase();
    setState(() {
      _errorMessage = null;
      _isCheckingLink = true;
    });
    try {
      final verified = await DI.authRepo.checkEmailVerificationStatus(cleanEmail);
      if (!mounted) return;
      if (verified) {
        await DI.userRepo.markEmailVerified(
          userId: widget.userId,
          email: cleanEmail,
        );
        _cooldownTimer?.cancel();
        if (!mounted) return;
        setState(() {
          _cooldownSeconds = 0;
          _linkSent = false;
          _otpSent = false;
          _statusMessage = 'Email $cleanEmail verified & linked cleanly.';
        });
        widget.onVerifiedChanged(cleanEmail);
      } else {
        setState(() {
          _errorMessage =
              'Email not confirmed yet. Open the verification link sent to $cleanEmail, then tap again.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = e.toString().replaceAll('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isCheckingLink = false);
    }
  }

  Future<void> _verifyEmailWithGoogle() async {
    if (_isGoogleVerifying || widget.kind != ContactChannelKind.email) return;
    final typedEmail = widget.controller.text.trim().toLowerCase();
    setState(() {
      _errorMessage = null;
      _statusMessage = null;
      _isGoogleVerifying = true;
    });

    try {
      if (typedEmail.isNotEmpty && RegExp(r'^[\w\.-]+@[\w-]+\.\w{2,}$').hasMatch(typedEmail)) {
        await AuthIdentityService.instance.ensureEmailAvailableForUser(
          email: typedEmail,
          currentUserId: widget.userId,
          expectedRole: widget.role,
          currentPhone: widget.linkedPhone,
        );
      }

      if (widget.userId.trim().isNotEmpty) {
        LocalStorageService.setString('pending_google_link_user_id', widget.userId.trim());
      }
      final rawPhone = (widget.linkedPhone ?? '').trim().isNotEmpty
          ? widget.linkedPhone!
          : (LocalStorageService.getString('active_session_phone') ?? '');
      final cleanPhone = PhoneNumberUtil.cleanIndianPhone(rawPhone);
      if (cleanPhone.length == 10) {
        LocalStorageService.setString('pending_google_link_phone', cleanPhone);
      }

      final started = await DI.authRepo.signInWithGoogle(
        role: widget.role,
        loginHint: typedEmail.isNotEmpty ? typedEmail : null,
      );
      if (!started) {
        LocalStorageService.remove('pending_google_link_user_id');
        LocalStorageService.remove('pending_google_link_phone');
        return;
      }

      // Non-redirect / in-memory / deep-link sessions resolve through this handler
      await _completeGoogleEmailVerification();
    } catch (e) {
      LocalStorageService.remove('pending_google_link_user_id');
      LocalStorageService.remove('pending_google_link_phone');
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceAll('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _isGoogleVerifying = false);
    }
  }

  Future<void> _completeGoogleEmailVerification() async {
    if (_isResolvingOAuthCallback) return;
    _isResolvingOAuthCallback = true;
    try {
      final current = await DI.authRepo.getCurrentUser();
      final currentEmail = (current?.email ?? '').trim().toLowerCase();
      if (current != null &&
          currentEmail.isNotEmpty &&
          !currentEmail.endsWith('@shramsetu.internal')) {
        final resolution = await AuthIdentityService.instance.resolveGoogleSignIn(
          user: current,
          portalRole: widget.role,
        );
        if (!mounted) return;
        _cooldownTimer?.cancel();
        widget.controller.text = resolution.email;
        setState(() {
          _cooldownSeconds = 0;
          _otpSent = false;
          _rateLimited = false;
          _otpCtrl.clear();
          _statusMessage = 'Email ${resolution.email} verified via Google Account.';
        });
        widget.onVerifiedChanged(resolution.email);
      }
    } catch (e) {
      LocalStorageService.remove('pending_google_link_user_id');
      LocalStorageService.remove('pending_google_link_phone');
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceAll('Exception: ', '');
        });
      }
    } finally {
      _isResolvingOAuthCallback = false;
      if (mounted && _isGoogleVerifying) {
        setState(() => _isGoogleVerifying = false);
      }
    }
  }

  Future<void> _verifyOtp() async {
    final code = _otpCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (code.length != 6) {
      setState(() => _errorMessage = 'Please enter the 6-digit verification code.');
      return;
    }

    setState(() {
      _errorMessage = null;
      _isVerifying = true;
    });

    try {
      if (widget.kind == ContactChannelKind.email) {
        final cleanEmail = widget.controller.text.trim().toLowerCase();
        final ok = await DI.authRepo.verifyEmailVerificationOtp(
          email: cleanEmail,
          otp: code,
        );
        if (!ok) {
          throw Exception('Invalid or expired email OTP code.');
        }
        await DI.userRepo.markEmailVerified(
          userId: widget.userId,
          email: cleanEmail,
        );
        if (!mounted) return;
        setState(() {
          _otpSent = false;
          _otpCtrl.clear();
          _statusMessage = 'Email verified & set as primary login identity.';
        });
        widget.onVerifiedChanged(cleanEmail);
      } else {
        final cleanPhone = PhoneNumberUtil.cleanIndianPhone(widget.controller.text.trim());
        final ok = await DI.authRepo.verifyLinkPhoneOtp(
          phone: cleanPhone,
          otp: code,
        );
        if (!ok) {
          throw Exception('Invalid SMS OTP code. Please check and retry.');
        }
        await DI.userRepo.markPhoneVerified(
          userId: widget.userId,
          phone: cleanPhone,
        );
        if (!mounted) return;
        setState(() {
          _otpSent = false;
          _otpCtrl.clear();
          _statusMessage = 'Mobile +91 $cleanPhone verified & linked.';
        });
        widget.onVerifiedChanged(cleanPhone);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceAll('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _isVerifying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEmail = widget.kind == ContactChannelKind.email;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: widget.controller,
          enabled: widget.enabled && !widget.isVerified,
          keyboardType: isEmail ? TextInputType.emailAddress : TextInputType.phone,
          inputFormatters: isEmail ? null : [IndianPhoneNumberFormatter()],
          validator: widget.validator,
          onChanged: (_) {
            if (_otpSent || _linkSent || _errorMessage != null || _rateLimited) {
              setState(() {
                _otpSent = false;
                _linkSent = false;
                _rateLimited = false;
                _errorMessage = null;
                _statusMessage = null;
              });
            }
          },
          decoration: InputDecoration(
            labelText: widget.labelText,
            hintText: widget.hintText,
            prefixIcon: Icon(
              isEmail ? Icons.email_outlined : Icons.phone_android_outlined,
              color: AppColors.primary,
              size: 20,
            ),
            suffixIcon: widget.isVerified
                ? Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.forestGreenContainer,
                        borderRadius: AppRadius.radiusFull,
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.verified, size: 14, color: AppColors.forestGreen),
                          SizedBox(width: 4),
                          Text(
                            'Verified',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.forestGreen,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: TextButton(
                      onPressed: (!widget.enabled || _isSending || _cooldownSeconds > 0)
                          ? null
                          : _sendOtp,
                      child: _isSending
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              _cooldownSeconds > 0
                                  ? '${_cooldownSeconds}s'
                                  : (_otpSent ? 'Resend' : 'Verify'),
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                    ),
                  ),
            suffixIconConstraints: const BoxConstraints(minHeight: 32, minWidth: 64),
            filled: true,
            fillColor: widget.isVerified
                ? AppColors.forestGreenContainer.withValues(alpha: 0.25)
                : AppColors.surfaceContainerLowest,
            border: OutlineInputBorder(
              borderRadius: AppRadius.radiusMd,
              borderSide: const BorderSide(color: AppColors.outlineVariant),
            ),
          ),
        ),
        if (!widget.isVerified && _otpSent) ...[
          const SizedBox(height: AppSpacing.spacingXs),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.surfaceContainerLow,
              borderRadius: AppRadius.radiusMd,
              border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_statusMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _statusMessage!,
                      style: AppTypography.bodySm.copyWith(
                        color: AppColors.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _otpCtrl,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: 'Enter 6-digit OTP',
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: AppRadius.radiusSm,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.onPrimary,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                      onPressed: _isVerifying ? null : _verifyOtp,
                      child: _isVerifying
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('Confirm'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        if (!widget.isVerified && isEmail && _linkSent) ...[
          const SizedBox(height: AppSpacing.spacingXs),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceContainerLow,
              borderRadius: AppRadius.radiusMd,
              border: Border.all(color: AppColors.forestGreen.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_statusMessage != null)
                  Text(
                    _statusMessage!,
                    style: AppTypography.bodySm.copyWith(
                      color: AppColors.primary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    key: const Key('confirm_email_link_button'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.forestGreen,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                      shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusMd),
                    ),
                    onPressed: _isCheckingLink ? null : _confirmEmailLink,
                    icon: _isCheckingLink
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.mark_email_read_outlined, size: 18),
                    label: Text(
                      _isCheckingLink ? 'Checking Status...' : 'I Clicked the Link — Confirm',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (!widget.isVerified && isEmail && _rateLimited) ...[
          const SizedBox(height: AppSpacing.spacingXs),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF8EB),
              borderRadius: AppRadius.radiusMd,
              border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.45)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.bolt, size: 16, color: Color(0xFFD97706)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _statusMessage ??
                            'Hourly email OTP limit reached. Verify instantly with Google instead — no code required.',
                        style: AppTypography.bodySm.copyWith(
                          color: const Color(0xFF92400E),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const Key('verify_email_with_google_button'),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: AppColors.outlineVariant),
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                      shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusMd),
                    ),
                    onPressed: _isGoogleVerifying ? null : _verifyEmailWithGoogle,
                    icon: _isGoogleVerifying
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const GoogleLogoIcon(size: 18),
                    label: Text(
                      _isGoogleVerifying
                          ? 'Connecting to Google...'
                          : 'Verify Instantly with Google',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_errorMessage != null) ...[
          const SizedBox(height: 6),
          Text(
            _errorMessage!,
            style: AppTypography.bodySm.copyWith(
              color: AppColors.error,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        if (!widget.isVerified && !_otpSent && !_linkSent && !_rateLimited && (isEmail || _errorMessage == null)) ...[
          const SizedBox(height: 6),
          if (isEmail)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  'Mandatory: verify via OTP or instant Google confirmation.',
                  style: AppTypography.labelSm.copyWith(
                    color: AppColors.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
                InkWell(
                  key: const Key('verify_email_with_google_button'),
                  onTap: _isGoogleVerifying ? null : _verifyEmailWithGoogle,
                  borderRadius: AppRadius.radiusFull,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceContainerLowest,
                      borderRadius: AppRadius.radiusFull,
                      border: Border.all(color: AppColors.outlineVariant),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_isGoogleVerifying)
                          const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(strokeWidth: 1.8),
                          )
                        else
                          const GoogleLogoIcon(size: 13),
                        const SizedBox(width: 6),
                        Text(
                          _isGoogleVerifying ? 'Connecting...' : 'Verify with Google',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            )
          else
            Text(
              'Mandatory: tap Verify to confirm this mobile number via OTP.',
              style: AppTypography.labelSm.copyWith(
                color: AppColors.onSurfaceVariant,
                fontSize: 11,
              ),
            ),
        ],
      ],
    );
  }
}
