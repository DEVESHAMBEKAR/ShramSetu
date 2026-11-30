import 'package:flutter/material.dart';
import '../config/dependency_injection.dart';
import '../config/app_config.dart';
import '../services/local_storage_service.dart';
import '../theme/app_colors.dart';
import '../utils/phone_number_util.dart';

/// Protects application routes by validating current user authentication and role permissions.
/// If unauthenticated or role does not match, redirects to fallbackRoute.
class RoleGuard extends StatefulWidget {
  final String requiredRole;
  final Widget child;
  final String fallbackRoute;

  const RoleGuard({
    super.key,
    required this.requiredRole,
    required this.child,
    required this.fallbackRoute,
  });

  @override
  State<RoleGuard> createState() => _RoleGuardState();
}

class _RoleGuardState extends State<RoleGuard> {
  bool _isLoading = true;
  bool _isAuthorized = false;

  @override
  void initState() {
    super.initState();
    _checkAuthorization();
  }

  Future<void> _checkAuthorization() async {
    try {
      var user = await DI.authRepo.getCurrentUser();
      if (user == null && !AppConfig.useMockData) {
        // Allow brief moment for web localStorage session recovery
        for (int i = 0; i < 3; i++) {
          await Future.delayed(const Duration(milliseconds: 100));
          user = await DI.authRepo.getCurrentUser();
          if (user != null) break;
        }
      }

      if (user == null) {
        _handleUnauthorized();
        return;
      }

      final metaRole = (user.appMetadata['role'] ?? user.userMetadata?['role'])?.toString().toUpperCase();
      String? role = await DI.authRepo.getUserRole();
      final cleanPhone = PhoneNumberUtil.cleanIndianPhone(user.phone ?? '');
      if (role == null && metaRole == null) {
        role = (cleanPhone.isNotEmpty ? await DI.userRepo.getUserRoleByPhone(cleanPhone) : null) ??
            await DI.userRepo.getUserRole(user.id);
      }
      if (role == null && metaRole == null && cleanPhone.isNotEmpty) {
        final cachedRole = LocalStorageService.getString('user_role_$cleanPhone');
        if (cachedRole != null && cachedRole.isNotEmpty) {
          role = cachedRole.toUpperCase();
        } else if (LocalStorageService.getBool('worker_registered_$cleanPhone') == true) {
          role = 'WORKER';
        } else if (LocalStorageService.getBool('customer_is_complete_$cleanPhone') == true) {
          role = 'CUSTOMER';
        }
      }
      if (role == null && metaRole == null) {
        final savedSessionRole = LocalStorageService.getString('active_session_role');
        if (savedSessionRole != null && savedSessionRole.isNotEmpty) {
          role = savedSessionRole.toUpperCase();
        }
      }

      // Normalize required role for comparison
      final required = widget.requiredRole.toUpperCase();
      final roleUpper = role?.toUpperCase();

      // Check direct role match
      bool authorized = (roleUpper != null && roleUpper == required) ||
          (metaRole != null && metaRole == required);

      // ADMIN route accepts ADMIN, SUPER_ADMIN, and FEDERATION_ADMIN
      if (!authorized && required == 'ADMIN') {
        authorized = roleUpper == 'SUPER_ADMIN' ||
            roleUpper == 'FEDERATION_ADMIN' ||
            metaRole == 'SUPER_ADMIN' ||
            metaRole == 'FEDERATION_ADMIN';
      }

      // CUSTOMER route: Strictly disallow workers and admins
      if (!authorized && required == 'CUSTOMER') {
        final isOtherRole = roleUpper == 'ADMIN' ||
            roleUpper == 'SUPER_ADMIN' ||
            roleUpper == 'FEDERATION_ADMIN' ||
            roleUpper == 'WORKER' ||
            metaRole == 'ADMIN' ||
            metaRole == 'SUPER_ADMIN' ||
            metaRole == 'FEDERATION_ADMIN' ||
            metaRole == 'WORKER';
        if (!isOtherRole && (roleUpper == null || roleUpper == 'CUSTOMER')) {
          authorized = true;
        }
      }

      // WORKER route: Strictly disallow customers and admins
      if (!authorized && required == 'WORKER') {
        final isOtherRole = roleUpper == 'ADMIN' ||
            roleUpper == 'SUPER_ADMIN' ||
            roleUpper == 'FEDERATION_ADMIN' ||
            roleUpper == 'CUSTOMER' ||
            metaRole == 'ADMIN' ||
            metaRole == 'SUPER_ADMIN' ||
            metaRole == 'FEDERATION_ADMIN' ||
            metaRole == 'CUSTOMER';
        if (!isOtherRole && (roleUpper == null || roleUpper == 'WORKER')) {
          authorized = true;
        }
      }

      if (authorized) {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _isAuthorized = true;
          });
        }
      } else {
        _handleUnauthorized();
      }
    } catch (_) {
      _handleUnauthorized();
    }
  }

  void _handleUnauthorized() {
    if (mounted) {
      setState(() {
        _isLoading = false;
        _isAuthorized = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Navigator.of(context).pushReplacementNamed(widget.fallbackRoute);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        backgroundColor: AppColors.surface,
        body: Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      );
    }

    if (_isAuthorized) {
      return widget.child;
    }

    return const Scaffold(
      backgroundColor: AppColors.surface,
      body: SizedBox.shrink(),
    );
  }
}
