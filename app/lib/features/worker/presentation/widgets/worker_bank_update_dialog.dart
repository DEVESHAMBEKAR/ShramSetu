import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../../../core/config/dependency_injection.dart';
import '../../../../core/repositories/i_storage_repository.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../shared/widgets/document_viewer/document_viewer_modal.dart';
import '../../data/models/worker_models.dart';

/// Shows a mandatory bank & passbook update popup for currently verified workers
/// who have missing or unverified bank payout details.
Future<bool> showWorkerBankUpdatePopup(
  BuildContext context, {
  required WorkerProfile worker,
  VoidCallback? onSaved,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _WorkerBankUpdateDialog(
      worker: worker,
      onSaved: onSaved,
    ),
  );
  return result == true;
}

class _WorkerBankUpdateDialog extends StatelessWidget {
  final WorkerProfile worker;
  final VoidCallback? onSaved;

  const _WorkerBankUpdateDialog({
    required this.worker,
    this.onSaved,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 720),
        child: WorkerBankPayoutPanel(
          worker: worker,
          isDialog: true,
          onSaved: () {
            onSaved?.call();
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop(true);
            }
          },
          onClose: () => Navigator.of(context).pop(false),
        ),
      ),
    );
  }
}

/// Dedicated Bank Details & Passbook Verification tab shown for currently
/// verified workers whose bank account is missing or pending verification.
class WorkerBankSetupTab extends StatelessWidget {
  final WorkerProfile worker;
  final VoidCallback onUpdated;
  final VoidCallback onOpenPopup;

  const WorkerBankSetupTab({
    super.key,
    required this.worker,
    required this.onUpdated,
    required this.onOpenPopup,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: Text(
          'Bank Account Verification',
          style: AppTypography.titleLg.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold),
        ),
        actions: [
          TextButton.icon(
            onPressed: onOpenPopup,
            icon: const Icon(Icons.open_in_new, size: 16),
            label: const Text('Popup Form'),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Card(
              elevation: 0,
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: const BorderSide(color: AppColors.outlineVariant),
              ),
              child: WorkerBankPayoutPanel(
                worker: worker,
                isDialog: false,
                onSaved: onUpdated,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class WorkerBankPayoutPanel extends StatefulWidget {
  final WorkerProfile worker;
  final bool isDialog;
  final VoidCallback? onSaved;
  final VoidCallback? onClose;

  const WorkerBankPayoutPanel({
    super.key,
    required this.worker,
    this.isDialog = false,
    this.onSaved,
    this.onClose,
  });

  @override
  State<WorkerBankPayoutPanel> createState() => _WorkerBankPayoutPanelState();
}

class _WorkerBankPayoutPanelState extends State<WorkerBankPayoutPanel> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _holderCtrl;
  late final TextEditingController _bankNameCtrl;
  late final TextEditingController _accountCtrl;
  late final TextEditingController _ifscCtrl;
  late final TextEditingController _branchCtrl;
  late final TextEditingController _upiCtrl;

  bool _isSaving = false;
  bool _isUploadingPassbook = false;
  Map<String, dynamic>? _passbookDoc;

  @override
  void initState() {
    super.initState();
    final w = widget.worker;
    _holderCtrl = TextEditingController(text: w.bankAccountHolder ?? w.name);
    _bankNameCtrl = TextEditingController(text: w.bankName ?? '');
    _accountCtrl = TextEditingController(text: w.bankAccountNumber ?? '');
    _ifscCtrl = TextEditingController(text: w.ifscCode ?? '');
    _branchCtrl = TextEditingController(text: w.branchName ?? '');
    _upiCtrl = TextEditingController(text: w.upiId ?? '');
    _loadPassbook();
  }

  @override
  void dispose() {
    _holderCtrl.dispose();
    _bankNameCtrl.dispose();
    _accountCtrl.dispose();
    _ifscCtrl.dispose();
    _branchCtrl.dispose();
    _upiCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPassbook() async {
    try {
      final docs = await DI.workerRepo.getVerificationDocuments(widget.worker.id);
      if (!mounted) return;
      setState(() {
        _passbookDoc = docs.where((d) => d['document_type'] == 'BANK_PASSBOOK').firstOrNull;
      });
    } catch (_) {}
  }

  Future<void> _uploadPassbook() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
    );
    if (files.isEmpty) return;
    final picked = files.first;
    setState(() => _isUploadingPassbook = true);
    try {
      final bytes = await picked.readAsBytes();
      final ext = picked.extension?.toLowerCase() ?? 'jpg';
      final mimeType = ext == 'pdf' ? 'application/pdf' : 'image/$ext';
      final ts = DateTime.now().millisecondsSinceEpoch;
      final storagePath = '${widget.worker.id}/BANK_PASSBOOK-$ts.$ext';

      await DI.storageRepo.uploadFile(
        bucket: StorageBucket.workerDocuments,
        path: storagePath,
        fileBytes: bytes,
        mimeType: mimeType,
      );
      await DI.workerRepo.submitVerificationDocument(
        widget.worker.id,
        'BANK_PASSBOOK',
        storagePath,
        picked.name,
        mimeType,
        bytes.length,
      );
      await _loadPassbook();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF2E7D32),
            content: Text('Bank Passbook uploaded successfully!'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Passbook upload failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploadingPassbook = false);
    }
  }

  Future<void> _saveBankDetails() async {
    if (!_formKey.currentState!.validate()) return;
    if (_passbookDoc == null && !widget.worker.hasBankDetails) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFFE65100),
          content: Text('Please upload your Bank Passbook / Cancelled Cheque before submitting.'),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      await DI.workerRepo.updateWorkerBankDetails(
        widget.worker.id,
        accountHolderName: _holderCtrl.text.trim(),
        accountNumber: _accountCtrl.text.replaceAll(RegExp(r'\s+'), ''),
        ifscCode: _ifscCtrl.text.trim().toUpperCase(),
        bankName: _bankNameCtrl.text.trim(),
        branchName: _branchCtrl.text.trim().isNotEmpty ? _branchCtrl.text.trim() : null,
        upiId: _upiCtrl.text.trim().isNotEmpty ? _upiCtrl.text.trim() : null,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.primary,
            content: Text('Bank details saved! Work unlocks once Federation Admin verifies your passbook.'),
          ),
        );
      }
      widget.onSaved?.call();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update bank details: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.worker;
    final missingDetails = !w.hasBankDetails;
    final bankStatus = w.bankVerificationStatus.toUpperCase();
    final passbookStatus = (_passbookDoc?['status']?.toString() ?? '').toUpperCase();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF3E0),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.account_balance, color: Color(0xFFE65100), size: 22),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    missingDetails ? 'Add Payout Bank Account' : 'Bank Verification Required',
                    style: AppTypography.titleMd.copyWith(fontWeight: FontWeight.bold, color: AppColors.primary),
                  ),
                ),
                if (widget.isDialog && widget.onClose != null)
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: widget.onClose,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: missingDetails ? const Color(0xFFFFEBEE) : const Color(0xFFFFF8E1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: missingDetails ? AppColors.error.withValues(alpha: 0.4) : const Color(0xFFFFB74D),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    missingDetails
                        ? 'Action Required: Bank Details Missing'
                        : 'Pending Federation Admin Bank Verification ($bankStatus)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: missingDetails ? AppColors.error : const Color(0xFFBF360C),
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Until your Bank Account and Passbook are verified by your Federation Admin, Duty Mode and Job Acceptance remain paused.',
                    style: TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant, height: 1.3),
                  ),
                  if (w.bankVerificationRemarks != null && w.bankVerificationRemarks!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Admin Remarks: ${w.bankVerificationRemarks}',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.error),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _holderCtrl,
              decoration: InputDecoration(
                labelText: 'Account Holder Name *',
                prefixIcon: const Icon(Icons.person_outline, size: 20),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              validator: (v) => (v == null || v.trim().length < 2) ? 'Enter account holder name' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _bankNameCtrl,
              decoration: InputDecoration(
                labelText: 'Bank Name *',
                prefixIcon: const Icon(Icons.account_balance, size: 20),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              validator: (v) => (v == null || v.trim().length < 2) ? 'Enter bank name' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _accountCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Bank Account Number *',
                prefixIcon: const Icon(Icons.numbers, size: 20),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              validator: (v) {
                final clean = (v ?? '').replaceAll(RegExp(r'\s+'), '');
                if (!RegExp(r'^\d{9,18}$').hasMatch(clean)) {
                  return 'Enter valid 9-18 digit account number';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _ifscCtrl,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: 'IFSC Code *',
                hintText: 'e.g. SBIN0001234',
                prefixIcon: const Icon(Icons.qr_code_2_outlined, size: 20),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              validator: (v) {
                final clean = (v ?? '').trim().toUpperCase();
                if (!RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$').hasMatch(clean)) {
                  return 'Enter valid 11-char IFSC (e.g. SBIN0001234)';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _branchCtrl,
              decoration: InputDecoration(
                labelText: 'Branch Name (Optional)',
                prefixIcon: const Icon(Icons.store_mall_directory_outlined, size: 20),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _upiCtrl,
              decoration: InputDecoration(
                labelText: 'UPI ID (Optional)',
                hintText: 'e.g. name@okicici',
                prefixIcon: const Icon(Icons.currency_rupee_outlined, size: 20),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              validator: (v) {
                final clean = (v ?? '').trim();
                if (clean.isEmpty) return null;
                if (!RegExp(r'^[\w.\-]+@[\w.\-]+$').hasMatch(clean)) {
                  return 'Enter a valid UPI ID';
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.menu_book_outlined, size: 18, color: AppColors.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Bank Passbook / Cancelled Cheque *',
                          style: AppTypography.bodyMd.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (passbookStatus.isNotEmpty)
                        Text(
                          passbookStatus,
                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFE65100)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _passbookDoc != null
                        ? 'File: ${_passbookDoc!['file_name'] ?? 'Passbook uploaded'}'
                        : 'Upload passbook front page or cancelled cheque (PDF, JPG, PNG)',
                    style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (_passbookDoc != null) ...[
                        OutlinedButton.icon(
                          onPressed: () => DocumentViewerModal.show(context, doc: _passbookDoc!),
                          icon: const Icon(Icons.visibility_outlined, size: 16),
                          label: const Text('View'),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isUploadingPassbook ? null : _uploadPassbook,
                          icon: _isUploadingPassbook
                              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.upload_file, size: 16),
                          label: Text(_passbookDoc == null ? 'Upload Passbook *' : 'Replace Passbook'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.onPrimary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _isSaving ? null : _saveBankDetails,
                child: _isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                      )
                    : const Text(
                        'Save & Submit for Bank Verification',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
