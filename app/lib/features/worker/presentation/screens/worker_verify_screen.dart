import 'package:flutter/material.dart';
import '../../../../core/config/dependency_injection.dart';
import '../../data/models/worker_models.dart';

/// Public QR Verification screen reached via `/verify/worker/<token>` or
/// in-app "Verify QR Live" check from the Worker ID Card dialog.
class WorkerVerifyScreen extends StatefulWidget {
  final String identifier;
  final WorkerProfile? fallbackWorker;

  const WorkerVerifyScreen({
    super.key,
    required this.identifier,
    this.fallbackWorker,
  });

  @override
  State<WorkerVerifyScreen> createState() => _WorkerVerifyScreenState();
}

class _WorkerVerifyScreenState extends State<WorkerVerifyScreen> {
  late Future<Map<String, dynamic>?> _lookupFuture;

  @override
  void initState() {
    super.initState();
    _lookupFuture = _verify();
  }

  Future<Map<String, dynamic>?> _verify() async {
    try {
      final res = await DI.workerRepo.verifyWorkerByToken(widget.identifier);
      if (res != null && res['found'] == true) return res;
    } catch (_) {}

    final w = widget.fallbackWorker;
    if (w != null) {
      return {
        'found': true,
        'worker_id': w.id,
        'worker_code': w.formattedWorkerId,
        'country_code': w.countryCode,
        'verification_token': w.effectiveVerificationToken,
        'full_name': w.name,
        'avatar_url': w.profileImage,
        'trade': w.trade ?? (w.skills.isNotEmpty ? w.skills.first : 'Skilled Service'),
        'primary_skill': w.primarySkill ?? (w.skills.isNotEmpty ? w.skills.join(', ') : 'Skilled Service'),
        'experience_years': int.tryParse(RegExp(r'\d+').firstMatch(w.experience)?.group(0) ?? '') ?? 0,
        'federation_name': w.guildName,
        'service_area': w.serviceAreas.isNotEmpty ? w.serviceAreas.join(', ') : w.serviceLocation,
        'worker_status': w.verificationStatus.toDb(),
        'is_verified': w.isVerified,
        'is_available': w.isAvailable,
        'issued_at': (w.registeredAt ?? DateTime.now()).toIso8601String(),
      };
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF0D3557);
    const orange = Color(0xFFF58220);

    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FA),
      appBar: AppBar(
        backgroundColor: navy,
        foregroundColor: Colors.white,
        title: const Text('ShramSetu Live ID Verification'),
      ),
      body: FutureBuilder<Map<String, dynamic>?>(
        future: _lookupFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data;
          if (data == null || data['found'] != true) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.qr_code_2, size: 64, color: Colors.grey),
                    const SizedBox(height: 12),
                    const Text(
                      'Worker Identity Not Found',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: navy),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Token / ID "${widget.identifier}" does not match an active ShramSetu worker record.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFF64748B)),
                    ),
                    const SizedBox(height: 18),
                    ElevatedButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: const Text('Back'),
                    ),
                  ],
                ),
              ),
            );
          }

          final isVerified = data['is_verified'] == true;
          final isActive = data['is_available'] == true;
          final name = data['full_name']?.toString() ?? 'ShramSetu Worker';
          final code = data['worker_code']?.toString() ?? widget.identifier;
          final trade = data['trade']?.toString() ?? 'Skilled Trade';
          final fed = data['federation_name']?.toString() ?? 'Cooperative Federation';
          final area = data['service_area']?.toString() ?? 'Authorized Area';
          final avatar = data['avatar_url']?.toString() ?? '';

          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Card(
                  elevation: 2,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: isVerified ? const Color(0xFFE8F5E9) : const Color(0xFFFFF8E1),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isVerified ? const Color(0xFF81C784) : const Color(0xFFFFB74D),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                isVerified ? Icons.verified : Icons.hourglass_top_rounded,
                                color: isVerified ? const Color(0xFF16803B) : const Color(0xFFE65100),
                                size: 28,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isVerified ? 'Verified Worker' : 'Pending Cooperative Verification',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                        color: isVerified ? const Color(0xFF16803B) : const Color(0xFFE65100),
                                      ),
                                    ),
                                    Text(
                                      'Official ShramSetu Cooperative Credential',
                                      style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Container(
                              width: 72,
                              height: 82,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFFCBD5E1)),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: avatar.startsWith('http')
                                  ? Image.network(
                                      avatar,
                                      fit: BoxFit.cover,
                                      errorBuilder: (context, error, stackTrace) => _initialAvatar(name, navy),
                                    )
                                  : _initialAvatar(name, navy),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: navy)),
                                  const SizedBox(height: 2),
                                  Text(
                                    'ID: $code',
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: orange),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '$trade • $fed',
                                    style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                                  ),
                                  const SizedBox(height: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: isActive ? const Color(0xFFE8F5E9) : const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      isActive ? 'Status: Active' : 'Status: Offline / Standby',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: isActive ? const Color(0xFF16803B) : const Color(0xFF64748B),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        const Divider(),
                        _kv('Trade / Primary Skill', data['primary_skill']?.toString() ?? trade),
                        _kv('Service Area', area),
                        _kv('Country Code', data['country_code']?.toString() ?? 'IN'),
                        _kv('Verification Status', isVerified ? 'Approved & Active' : (data['worker_status']?.toString() ?? 'Pending')),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () {
                              if (Navigator.of(context).canPop()) {
                                Navigator.of(context).pop();
                              } else {
                                Navigator.of(context).pushReplacementNamed('/onboarding');
                              }
                            },
                            icon: const Icon(Icons.arrow_back, size: 16),
                            label: const Text('Return to Portal'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _initialAvatar(String name, Color navy) {
    return Center(
      child: Text(
        name.isNotEmpty ? name[0].toUpperCase() : 'W',
        style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: navy),
      ),
    );
  }

  Widget _kv(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 135,
            child: Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF1E293B)),
            ),
          ),
        ],
      ),
    );
  }
}
