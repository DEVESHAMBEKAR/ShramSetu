import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../../../core/services/worker_id_card_export_service.dart';
import '../../data/models/worker_models.dart';
import '../screens/worker_verify_screen.dart';

/// Opens the official two-sided ShramSetu Worker Identity Card modal with
/// live QR code preview, verification test link, and PDF download/print actions.
Future<void> showWorkerIdCardModal(BuildContext context, WorkerProfile worker) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _WorkerIdCardDialog(worker: worker),
  );
}

class ShramSetuQrCodeView extends StatelessWidget {
  final String data;
  final double size;
  final Color color;

  const ShramSetuQrCodeView({
    super.key,
    required this.data,
    this.size = 110,
    this.color = const Color(0xFF0D3557),
  });

  @override
  Widget build(BuildContext context) {
    final barcode = pw.Barcode.qrCode(
      errorCorrectLevel: pw.BarcodeQRCorrectionLevel.high,
    );
    final elements = barcode.make(data, width: size, height: size);

    return Container(
      width: size + 12,
      height: size + 12,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFD0D9E2)),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(size, size),
            painter: _QrBarcodePainter(elements: elements, color: color),
          ),
          Container(
            width: size * 0.24,
            height: size * 0.24,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: const Color(0xFFF58220), width: 1.5),
            ),
            padding: const EdgeInsets.all(2),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: Image.asset(
                'assets/images/logo.jpg',
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => Icon(
                  Icons.verified_user,
                  size: size * 0.14,
                  color: color,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QrBarcodePainter extends CustomPainter {
  final Iterable<pw.BarcodeElement> elements;
  final Color color;

  _QrBarcodePainter({required this.elements, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    for (final el in elements) {
      if (el is pw.BarcodeBar && el.black) {
        canvas.drawRect(
          Rect.fromLTWH(el.left, el.top, el.width, el.height),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrBarcodePainter oldDelegate) =>
      oldDelegate.elements != elements || oldDelegate.color != color;
}

class WorkerIdentityCardView extends StatelessWidget {
  final WorkerProfile worker;
  final bool showBackSide;

  const WorkerIdentityCardView({
    super.key,
    required this.worker,
    this.showBackSide = false,
  });

  static const Color _navy = Color(0xFF0D3557);
  static const Color _orange = Color(0xFFF58220);

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 540),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: showBackSide ? _buildBackSide() : _buildFrontSide(),
    );
  }

  Widget _buildFrontSide() {
    final formattedId = worker.formattedWorkerId;
    final trade = worker.trade?.isNotEmpty == true
        ? worker.trade!
        : (worker.skills.isNotEmpty ? worker.skills.first : 'Skilled Service');
    final memberSince = WorkerIdCardExportService.formatIssueDate(worker.registeredAt);
    final isVerified = worker.isVerified;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Top Brand + Navy Badge Header matching attached template
        Container(
          color: Colors.white,
          child: Row(
            children: [
              Expanded(
                flex: 5,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.asset(
                          'assets/images/logo.jpg',
                          width: 32,
                          height: 32,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) =>
                              const Icon(Icons.home_repair_service, color: _navy, size: 28),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: RichText(
                                text: const TextSpan(
                                  children: [
                                    TextSpan(
                                      text: 'Shram',
                                      style: TextStyle(color: _navy, fontWeight: FontWeight.w900, fontSize: 17),
                                    ),
                                    TextSpan(
                                      text: 'Setu',
                                      style: TextStyle(color: _orange, fontWeight: FontWeight.w900, fontSize: 17),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const Text(
                              'LOCAL SKILLED SERVICES',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 7.5, fontWeight: FontWeight.bold, color: Color(0xFF475569), letterSpacing: 0.6),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Flexible(
                flex: 5,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                  decoration: const BoxDecoration(
                    color: _navy,
                    borderRadius: BorderRadius.only(bottomLeft: Radius.circular(24)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.badge_outlined, color: Colors.white, size: 15),
                      SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          'Worker Identity Card',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        // Body: Photo + Details + Live QR Code
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 400;
              final avatar = Container(
                width: compact ? 76 : 96,
                height: compact ? 95 : 120, // Exact 4:5 ID card portrait ratio
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                ),
                clipBehavior: Clip.antiAlias,
                child: worker.profileImage.startsWith('http')
                    ? Image.network(
                        worker.profileImage,
                        fit: BoxFit.cover,
                        alignment: const Alignment(0, -0.35),
                        errorBuilder: (context, error, stackTrace) => _avatarFallback(),
                      )
                    : _avatarFallback(),
              );

              final details = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    worker.name,
                    style: TextStyle(
                      fontSize: compact ? 16 : 19,
                      fontWeight: FontWeight.w800,
                      color: _navy,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: isVerified ? _orange : const Color(0xFFFFF3E0),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isVerified ? Icons.verified : Icons.hourglass_top_rounded,
                          size: 13,
                          color: isVerified ? Colors.white : const Color(0xFFE65100),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            isVerified ? 'Verified Worker' : worker.verificationStatus.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: isVerified ? Colors.white : const Color(0xFFE65100),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  _detailRow(Icons.work_outline, trade),
                  _detailRow(Icons.credit_card_outlined, 'Worker ID: $formattedId'),
                  _detailRow(Icons.location_on_outlined, worker.guildName),
                  _detailRow(Icons.calendar_today_outlined, 'Member Since : $memberSince'),
                ],
              );

              final qrBox = Column(
                children: [
                  ShramSetuQrCodeView(data: worker.publicVerificationUrl, size: compact ? 84 : 96),
                  const SizedBox(height: 4),
                  const Text(
                    'Scan to Verify',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: _navy),
                  ),
                ],
              );

              if (compact) {
                return Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        avatar,
                        const SizedBox(width: 12),
                        Expanded(child: details),
                      ],
                    ),
                    const SizedBox(height: 12),
                    qrBox,
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  avatar,
                  const SizedBox(width: 14),
                  Expanded(child: details),
                  const SizedBox(width: 10),
                  qrBox,
                ],
              );
            },
          ),
        ),
        // Bottom wave-accent Navy + Orange footer
        Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [_navy, Color(0xFF154A8A), _orange],
              stops: [0.0, 0.72, 1.0],
            ),
          ),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
          child: const Text(
            'TRUST  •  SKILL  •  SERVICE',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.1),
          ),
        ),
      ],
    );
  }

  Widget _buildBackSide() {
    final skillText = worker.primarySkill?.isNotEmpty == true
        ? worker.primarySkill!
        : (worker.skills.isNotEmpty ? worker.skills.join(', ') : (worker.trade ?? 'Skilled Trade'));
    final areaText = worker.serviceAreas.isNotEmpty
        ? worker.serviceAreas.join(', ')
        : worker.serviceLocation;
    final verText = worker.isVerified
        ? 'KYC, Skill & Federation Verified'
        : worker.verificationStatus.label;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: const BoxDecoration(color: _navy),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Row(
                  children: [
                    Icon(Icons.assignment_ind_outlined, color: Colors.white, size: 18),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Worker Details',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  worker.formattedWorkerId,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _orange, fontWeight: FontWeight.bold, fontSize: 11.5),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _backField(Icons.settings_outlined, 'Primary Skill', skillText),
              _backField(Icons.star_outline, 'Experience', worker.experience),
              _backField(Icons.location_on_outlined, 'Service Area', areaText),
              _backField(Icons.verified_user_outlined, 'Verification', verText, verifiedCheck: worker.isVerified),
              const SizedBox(height: 10),
              const Divider(),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.info_outline, size: 15, color: _navy),
                            SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Terms & Information',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _navy),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '• This ID is issued by ShramSetu in partnership with ${worker.guildName}.',
                          style: const TextStyle(fontSize: 11, color: Color(0xFF475569), height: 1.35),
                        ),
                        const Text(
                          '• Valid only for approved and active workers.',
                          style: TextStyle(fontSize: 11, color: Color(0xFF475569), height: 1.35),
                        ),
                        Text(
                          '• Verify this ID by scanning the QR code or visiting deveshambekar.github.io/ShramSetu.',
                          style: const TextStyle(fontSize: 11, color: Color(0xFF475569), height: 1.35),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.asset(
                      'assets/images/logo.jpg',
                      width: 44,
                      height: 44,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          const Icon(Icons.verified_user, color: _navy, size: 36),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [_orange, Color(0xFF154A8A), _navy],
              stops: [0.0, 0.3, 1.0],
            ),
          ),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
          child: const Text(
            'LOCAL SKILLED SERVICES',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.1),
          ),
        ),
      ],
    );
  }

  Widget _avatarFallback() {
    final letter = worker.name.isNotEmpty ? worker.name[0].toUpperCase() : 'W';
    return Center(
      child: Text(
        letter,
        style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold, color: _navy),
      ),
    );
  }

  Widget _detailRow(IconData icon, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 14, color: const Color(0xFF334155)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _backField(IconData icon, String label, String value, {bool verifiedCheck = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: _navy),
          const SizedBox(width: 8),
          SizedBox(
            width: 96,
            child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _navy)),
          ),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    value,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF334155)),
                  ),
                ),
                if (verifiedCheck) ...[
                  const SizedBox(width: 5),
                  const Icon(Icons.check_circle, size: 14, color: Color(0xFF16803B)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkerIdCardDialog extends StatefulWidget {
  final WorkerProfile worker;
  const _WorkerIdCardDialog({required this.worker});

  @override
  State<_WorkerIdCardDialog> createState() => _WorkerIdCardDialogState();
}

class _WorkerIdCardDialogState extends State<_WorkerIdCardDialog> {
  bool _showBackSide = false;
  bool _isDownloading = false;

  Future<void> _downloadPdf() async {
    setState(() => _isDownloading = true);
    try {
      await WorkerIdCardExportService.downloadIdCardPdf(widget.worker);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF16803B),
            content: Text('ID Card PDF ready: ${widget.worker.formattedWorkerId}-Worker-ID.pdf'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to generate ID Card PDF: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isDownloading = false);
    }
  }

  Future<void> _printPdf() async {
    setState(() => _isDownloading = true);
    try {
      await WorkerIdCardExportService.printOrSaveIdCardPdf(widget.worker);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Print preview failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isDownloading = false);
    }
  }

  Future<void> _copyHtmlTemplate() async {
    final html = WorkerIdCardExportService.buildPrintableHtmlCard(widget.worker);
    await Clipboard.setData(ClipboardData(text: html));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF0D3557),
          content: Text('Printable HTML ID Card copied to clipboard!'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.worker;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 760),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(Icons.badge, color: Color(0xFF0D3557)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Digital Worker Identity Card',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF0D3557)),
                        ),
                        Text(
                          'ID: ${w.formattedWorkerId} • ${w.countryCode}',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // Front / Back Flip Segmented Controls
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  ChoiceChip(
                    selected: !_showBackSide,
                    label: const Text('Front Side'),
                    selectedColor: const Color(0xFF0D3557),
                    labelStyle: TextStyle(
                      color: !_showBackSide ? Colors.white : const Color(0xFF0D3557),
                      fontWeight: FontWeight.bold,
                    ),
                    onSelected: (_) => setState(() => _showBackSide = false),
                  ),
                  ChoiceChip(
                    selected: _showBackSide,
                    label: const Text('Back Side'),
                    selectedColor: const Color(0xFF0D3557),
                    labelStyle: TextStyle(
                      color: _showBackSide ? Colors.white : const Color(0xFF0D3557),
                      fontWeight: FontWeight.bold,
                    ),
                    onSelected: (_) => setState(() => _showBackSide = true),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              WorkerIdentityCardView(worker: w, showBackSide: _showBackSide),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  ElevatedButton.icon(
                    onPressed: _isDownloading ? null : _downloadPdf,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0D3557),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: _isDownloading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.download_outlined, size: 18),
                    label: const Text('Download ID Card (PDF)', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  OutlinedButton.icon(
                    onPressed: _isDownloading ? null : _printPdf,
                    icon: const Icon(Icons.print_outlined, size: 18),
                    label: const Text('Print / Save PDF'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _copyHtmlTemplate,
                    icon: const Icon(Icons.code, size: 16),
                    label: const Text('Copy HTML Card'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => WorkerVerifyScreen(
                            identifier: w.effectiveVerificationToken,
                            fallbackWorker: w,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.qr_code_scanner, size: 18, color: Color(0xFF16803B)),
                    label: const Text('Verify QR Live', style: TextStyle(color: Color(0xFF16803B))),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
