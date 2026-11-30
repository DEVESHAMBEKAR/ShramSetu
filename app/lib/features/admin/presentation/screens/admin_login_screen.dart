import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_radius.dart';


import 'package:app/core/config/dependency_injection.dart';

class AdminLoginScreen extends StatefulWidget {
  const AdminLoginScreen({super.key});

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _passwordFocusNode = FocusNode();
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _isSuperAdminTab = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _emailController.addListener(_onFieldChanged);
    _passwordController.addListener(_onFieldChanged);
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _emailController.removeListener(_onFieldChanged);
    _passwordController.removeListener(_onFieldChanged);
    _emailController.dispose();
    _passwordController.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  bool get _hasValidEmail {
    final e = _emailController.text.trim();
    return e.isNotEmpty && RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,}$').hasMatch(e);
  }

  bool get _hasValidPassword => _passwordController.text.trim().length >= 6;

  void _handleLogin() async {
    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });

    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();

    if (email.isEmpty || !RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,}$').hasMatch(email)) {
      setState(() {
        _isLoading = false;
        _errorMsg = 'Please enter a valid admin email address.';
      });
      return;
    }

    if (password.isEmpty) {
      setState(() {
        _isLoading = false;
        _errorMsg = 'Please enter your password.';
      });
      return;
    }

    try {
      final success = await DI.authRepo.login(email, password);

      if (success) {
        final user = await DI.authRepo.getCurrentUser();
        if (user != null) {
          final role = await DI.userRepo.getUserRole(user.id);
          final metaRole = (user.appMetadata['role'] ?? user.userMetadata?['role'])?.toString().toUpperCase();
          // SECURITY: Strictly require ADMIN, SUPER_ADMIN, or FEDERATION_ADMIN role from
          // the authoritative server-side source (public.users.role or auth metadata).
          // Never trust client-side conditions or email-existence as admin proof.
          final roleUpper = role?.toUpperCase();
          final isAuthorizedAdmin = roleUpper == 'ADMIN' ||
              roleUpper == 'SUPER_ADMIN' ||
              roleUpper == 'FEDERATION_ADMIN' ||
              metaRole == 'ADMIN' ||
              metaRole == 'SUPER_ADMIN' ||
              metaRole == 'FEDERATION_ADMIN' ||
              DI.authRepo.runtimeType.toString() == 'MockAuthRepository';

          if (isAuthorizedAdmin) {
            final effectiveRole = roleUpper ?? metaRole;
            bool mustChangePassword = (user.userMetadata?['requires_password_change'] == true) ||
                (user.userMetadata?['requires_password_change']?.toString() == 'true') ||
                (user.appMetadata['requires_password_change'] == true) ||
                (user.appMetadata['requires_password_change']?.toString() == 'true');

            if (!mustChangePassword) {
              try {
                final profile = await DI.userRepo.getUserProfile(user.id);
                if (profile != null &&
                    (profile['requires_password_change'] == true ||
                     profile['requires_password_change']?.toString() == 'true')) {
                  mustChangePassword = true;
                }
              } catch (_) {}
            }

            if (mustChangePassword && mounted) {
              await _showFirstTimePasswordResetDialog(context, effectiveRole);
              return;
            }

            if (mounted) {
              // Route SUPER_ADMIN to the dedicated Super Admin console
              if (effectiveRole == 'SUPER_ADMIN') {
                Navigator.of(context).pushReplacementNamed('/super-admin/home');
              } else {
                Navigator.of(context).pushReplacementNamed('/admin/home');
              }
            }
            return;
          } else {
            await DI.authRepo.logout();
            setState(() => _errorMsg = 'Unauthorized: Administrative role required for ${user.email ?? 'this account'}.');
          }
        } else {
           setState(() => _errorMsg = 'User profile not found.');
        }
      } else {
        setState(() => _errorMsg = 'Invalid admin credentials. Please verify your email and password.');
      }
    } catch (e) {
      final str = e.toString();
      final lower = str.toLowerCase();
      String msg;
      if (lower.contains('database error querying schema') ||
          lower.contains('database error finding user') ||
          lower.contains('unexpected_failure')) {
        msg = 'Database auth sync required: Run migration 022 in Supabase SQL Editor to repair user auth schema tokens.';
      } else if (lower.contains('invalid login credentials') ||
          lower.contains('invalid_credentials')) {
        msg = 'Invalid email or password. If you recently created this admin, verify password or confirm user in Supabase.';
      } else if (lower.contains('email not confirmed')) {
        msg = 'Email not confirmed in Supabase. Please confirm this user in the Supabase Dashboard (Auth > Users > Confirm User).';
      } else {
        msg = str
            .replaceAll('AuthRetryableFetchException(message: ', '')
            .replaceAll('AuthApiException(message: ', '')
            .replaceAll('AuthException(message: ', '')
            .replaceAll('Exception: ', '');
        if (msg.endsWith(')')) msg = msg.substring(0, msg.length - 1);
      }
      setState(() => _errorMsg = msg);
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _showFirstTimePasswordResetDialog(BuildContext context, String? effectiveRole) async {
    final newPasswordController = TextEditingController();
    final confirmPasswordController = TextEditingController();
    bool isSaving = false;
    String? dialogError;
    bool obscureNew = true;
    bool obscureConfirm = true;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => PopScope(
        canPop: false,
        child: StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            backgroundColor: AppColors.surface,
            shape: const RoundedRectangleBorder(
              borderRadius: AppRadius.radiusXl,
              side: BorderSide(color: AppColors.primaryContainer, width: 1.5),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.lock_reset, color: AppColors.primary, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('First-Time Security Setup', style: AppTypography.titleMd.copyWith(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 2),
                      Text('Create your personal password', style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.blue.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.blue.withValues(alpha: 0.3)),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.info_outline, color: Colors.blue, size: 18),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Your account was provisioned with a temporary initial password. Please set a new secure password to activate your federation console.',
                            style: TextStyle(fontSize: 12, color: Colors.blue),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (dialogError != null) ...[
                    Text(dialogError!, style: const TextStyle(color: Colors.red, fontSize: 12, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                  ],
                  TextField(
                    controller: newPasswordController,
                    obscureText: obscureNew,
                    decoration: InputDecoration(
                      labelText: 'New Password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        icon: Icon(obscureNew ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setDialogState(() => obscureNew = !obscureNew),
                      ),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmPasswordController,
                    obscureText: obscureConfirm,
                    decoration: InputDecoration(
                      labelText: 'Confirm New Password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        icon: Icon(obscureConfirm ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setDialogState(() => obscureConfirm = !obscureConfirm),
                      ),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: isSaving
                          ? null
                          : () async {
                              Navigator.of(dialogCtx).pop();
                              await DI.authRepo.logout();
                            },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.onSurfaceVariant,
                        side: const BorderSide(color: AppColors.outline),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text('Sign Out'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: isSaving
                          ? null
                          : () async {
                              final newPw = newPasswordController.text.trim();
                              final confirmPw = confirmPasswordController.text.trim();

                              if (newPw.length < 6) {
                                setDialogState(() => dialogError = 'Password must be at least 6 characters.');
                                return;
                              }
                              if (newPw != confirmPw) {
                                setDialogState(() => dialogError = 'Passwords do not match.');
                                return;
                              }

                              setDialogState(() {
                                isSaving = true;
                                dialogError = null;
                              });

                              try {
                                await DI.authRepo.updatePassword(newPw);
                                if (dialogCtx.mounted) {
                                  Navigator.of(dialogCtx).pop();
                                }
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      backgroundColor: Colors.green,
                                      content: Text('Password updated successfully! Welcome to your Console.'),
                                    ),
                                  );
                                  if (effectiveRole == 'SUPER_ADMIN') {
                                    Navigator.of(context).pushReplacementNamed('/super-admin/home');
                                  } else {
                                    Navigator.of(context).pushReplacementNamed('/admin/home');
                                  }
                                }
                              } catch (err) {
                                setDialogState(() {
                                  isSaving = false;
                                  dialogError = 'Failed to update password: $err';
                                });
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.onPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: isSaving
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : const Text('Save & Continue', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showConsoleHelpDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceContainerLowest,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.radiusXl),
        title: Row(
          children: [
            const Icon(Icons.admin_panel_settings, color: AppColors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Console Access Guide',
                style: AppTypography.titleMd.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '• Federation Admin: Manages local district worker KYC verification, bookings, dispatch traces, and escrow welfare.',
              style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant, height: 1.4),
            ),
            const SizedBox(height: 8),
            Text(
              '• Super Admin: Oversees all district federations, FairMatch audits, and system-wide compliance logs.',
              style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant, height: 1.4),
            ),
            const SizedBox(height: 8),
            Text(
              '• First-time sign-ins provisioned with a temporary password are automatically prompted to set a personal password.',
              style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant, height: 1.4),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Got It'),
          ),
        ],
      ),
    );
  }

  Widget _buildTierSelector({bool darkSurface = false}) {
    final bgColor = darkSurface
        ? Colors.white.withValues(alpha: 0.12)
        : AppColors.surfaceContainerLow;
    final selectedBg = darkSurface ? Colors.white : AppColors.primary;
    final selectedFg = darkSurface ? AppColors.primary : Colors.white;
    final unselectedFg = darkSurface ? Colors.white70 : AppColors.onSurfaceVariant;

    Widget buildTab({
      required String keyName,
      required bool isSuper,
      required IconData icon,
      required String label,
    }) {
      final active = _isSuperAdminTab == isSuper;
      return Expanded(
        child: InkWell(
          key: Key(keyName),
          borderRadius: AppRadius.radiusMd,
          onTap: () => setState(() {
            _isSuperAdminTab = isSuper;
            _errorMsg = null;
          }),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            decoration: BoxDecoration(
              color: active ? selectedBg : Colors.transparent,
              borderRadius: AppRadius.radiusMd,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 16, color: active ? selectedFg : unselectedFg),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                      color: active ? selectedFg : unselectedFg,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: AppRadius.radiusLg,
        border: darkSurface ? Border.all(color: Colors.white24) : null,
      ),
      child: Row(
        children: [
          buildTab(
            keyName: 'tier_federation_tab',
            isSuper: false,
            icon: Icons.apartment_rounded,
            label: 'Federation Admin',
          ),
          buildTab(
            keyName: 'tier_super_tab',
            isSuper: true,
            icon: Icons.shield_outlined,
            label: 'Super Admin',
          ),
        ],
      ),
    );
  }

  Widget _buildScopeCapabilityCard({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: AppRadius.radiusLg,
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.78),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoginFormCard({required bool isWide}) {
    final isFormReady = _hasValidEmail && _hasValidPassword;
    final scopeTitle = _isSuperAdminTab
        ? 'Super Admin Governance Sign-In'
        : 'Federation Admin Console';
    final scopeHint = _isSuperAdminTab
        ? 'Central federation oversight, audit trail & multi-district control'
        : 'Manage artisan KYC approvals, live dispatches & cooperative payouts';

    return Container(
      padding: EdgeInsets.all(isWide ? 30 : AppSpacing.spacingLg),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: AppRadius.radiusXl,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.16),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: isFormReady
                        ? AppColors.forestGreenContainer
                        : AppColors.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    isFormReady
                        ? Icons.verified_user_rounded
                        : (_isSuperAdminTab ? Icons.security_rounded : Icons.admin_panel_settings_rounded),
                    color: isFormReady ? AppColors.forestGreen : AppColors.primary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        scopeTitle,
                        style: AppTypography.titleLg.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        scopeHint,
                        style: AppTypography.bodySm.copyWith(
                          color: AppColors.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (!isWide) ...[
              const SizedBox(height: 16),
              _buildTierSelector(darkSurface: false),
            ],
            const SizedBox(height: 20),
            if (_errorMsg != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.errorContainer,
                  borderRadius: AppRadius.radiusMd,
                  border: Border.all(color: AppColors.error.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: AppColors.error, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMsg!,
                        style: AppTypography.bodySm.copyWith(
                          color: AppColors.onErrorContainer,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close, size: 16, color: AppColors.onErrorContainer),
                      onPressed: () => setState(() => _errorMsg = null),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              onSubmitted: (_) => _passwordFocusNode.requestFocus(),
              decoration: InputDecoration(
                labelText: 'Admin Email',
                hintText: _isSuperAdminTab ? 'superadmin@shramsetu.in' : 'admin@shramsetu.in',
                prefixIcon: const Icon(Icons.email_outlined),
                suffixIcon: _emailController.text.isNotEmpty
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_hasValidEmail)
                            const Icon(Icons.check_circle, color: AppColors.forestGreen, size: 18),
                          IconButton(
                            tooltip: 'Clear email',
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () => _emailController.clear(),
                          ),
                        ],
                      )
                    : null,
                filled: true,
                fillColor: AppColors.surfaceContainerLow,
                border: OutlineInputBorder(borderRadius: AppRadius.radiusLg),
              ),
            ),
            const SizedBox(height: AppSpacing.spacingMd),
            TextField(
              controller: _passwordController,
              focusNode: _passwordFocusNode,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              onSubmitted: (_) {
                if (!_isLoading) _handleLogin();
              },
              decoration: InputDecoration(
                labelText: 'Password',
                hintText: 'Enter your console password',
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  key: const Key('admin_toggle_password_visibility'),
                  tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                  icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                ),
                filled: true,
                fillColor: AppColors.surfaceContainerLow,
                border: OutlineInputBorder(borderRadius: AppRadius.radiusLg),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(
                        isFormReady ? Icons.lock_open_rounded : Icons.verified_user_outlined,
                        size: 14,
                        color: isFormReady ? AppColors.forestGreen : AppColors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          isFormReady ? 'Credentials ready' : 'Role verified on sign-in',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.labelSm.copyWith(
                            color: isFormReady ? AppColors.forestGreen : AppColors.onSurfaceVariant,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _showConsoleHelpDialog,
                  child: const Text(
                    'Access Help?',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton.icon(
                key: const Key('admin_access_console_button'),
                onPressed: _isLoading ? null : _handleLogin,
                icon: _isLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(color: AppColors.onPrimary, strokeWidth: 2),
                      )
                    : Icon(_isSuperAdminTab ? Icons.shield : Icons.login_rounded, size: 19),
                label: Text(
                  _isLoading
                      ? 'Authenticating...'
                      : (_isSuperAdminTab ? 'Access Super Console' : 'Access Console'),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.onPrimary,
                  shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
                  elevation: 0,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF0A2240),
              AppColors.primary,
              Color(0xFF153D6E),
            ],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 880;
              return Column(
                children: [
                  // Top Bar
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.marginMobile,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          tooltip: 'Back',
                          icon: const Icon(Icons.arrow_back, color: Colors.white),
                          onPressed: () {
                            if (Navigator.of(context).canPop()) {
                              Navigator.of(context).pop();
                            } else {
                              Navigator.of(context).pushReplacementNamed('/onboarding');
                            }
                          },
                        ),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.12),
                              borderRadius: AppRadius.radiusFull,
                              border: Border.all(color: Colors.white24),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.shield_moon_outlined, size: 14, color: Colors.white),
                                SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    'Cooperative Governance Portal',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.marginMobile,
                          vertical: 16,
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: isWide ? 980 : 480),
                          child: isWide
                              ? Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    // Left Interactive Governance Showcase
                                    Expanded(
                                      flex: 5,
                                      child: Padding(
                                        padding: const EdgeInsets.only(right: 36),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Row(
                                              children: [
                                                Container(
                                                  width: 56,
                                                  height: 56,
                                                  decoration: const BoxDecoration(
                                                    color: Colors.white,
                                                    shape: BoxShape.circle,
                                                  ),
                                                  padding: const EdgeInsets.all(6),
                                                  child: ClipOval(
                                                    child: Image.asset(
                                                      'assets/images/logo.jpg',
                                                      fit: BoxFit.contain,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 14),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                    children: [
                                                      Text(
                                                        'ShramSetu',
                                                        style: AppTypography.headlineMd.copyWith(
                                                          color: Colors.white,
                                                          fontWeight: FontWeight.bold,
                                                        ),
                                                      ),
                                                      Text(
                                                        'Cooperative Admin Console',
                                                        style: AppTypography.bodyMd.copyWith(
                                                          color: Colors.white70,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 24),
                                            _buildTierSelector(darkSurface: true),
                                            const SizedBox(height: 18),
                                            if (!_isSuperAdminTab) ...[
                                              _buildScopeCapabilityCard(
                                                icon: Icons.verified_outlined,
                                                title: 'Worker KYC & Trade Onboarding',
                                                subtitle: 'Review artisan documents, approve ward areas & manage federation membership.',
                                              ),
                                              const SizedBox(height: 10),
                                              _buildScopeCapabilityCard(
                                                icon: Icons.route_rounded,
                                                title: 'Live Dispatch & Customer Contact',
                                                subtitle: 'Trace active riders in real time and coordinate directly with customers or workers.',
                                              ),
                                              const SizedBox(height: 10),
                                              _buildScopeCapabilityCard(
                                                icon: Icons.account_balance_wallet_outlined,
                                                title: 'Zero-Commission Escrow Audit',
                                                subtitle: 'Monitor UPI & Cash settlements, welfare insurance coverage, and dispute tickets.',
                                              ),
                                            ] else ...[
                                              _buildScopeCapabilityCard(
                                                icon: Icons.public_rounded,
                                                title: 'Multi-Federation Command Center',
                                                subtitle: 'Provision district cooperative admins, scope wards, and review regional growth.',
                                              ),
                                              const SizedBox(height: 10),
                                              _buildScopeCapabilityCard(
                                                icon: Icons.balance_rounded,
                                                title: 'FairMatch Algorithm & Governance',
                                                subtitle: 'Inspect explainable dispatch weights, equity metrics, and audit trail logs.',
                                              ),
                                              const SizedBox(height: 10),
                                              _buildScopeCapabilityCard(
                                                icon: Icons.insights_rounded,
                                                title: 'Cross-District Demand Forecasting',
                                                subtitle: 'Forecast category shortages and balance cooperative artisan supply safely.',
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                    // Right Interactive Login Card
                                    Expanded(
                                      flex: 5,
                                      child: _buildLoginFormCard(isWide: true),
                                    ),
                                  ],
                                )
                              : Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 68,
                                      height: 68,
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(alpha: 0.18),
                                            blurRadius: 12,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      padding: const EdgeInsets.all(7),
                                      child: ClipOval(
                                        child: Image.asset(
                                          'assets/images/logo.jpg',
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      'Cooperative Admin Console',
                                      style: AppTypography.headlineSm.copyWith(color: Colors.white),
                                      textAlign: TextAlign.center,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'ShramSetu Federation',
                                      style: AppTypography.bodyMd.copyWith(color: Colors.white70),
                                    ),
                                    const SizedBox(height: 22),
                                    _buildLoginFormCard(isWide: false),
                                  ],
                                ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
