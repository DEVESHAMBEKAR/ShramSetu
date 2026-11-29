import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'invoice_file_saver_stub.dart'
    if (dart.library.io) 'invoice_file_saver_io.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/models/invoice_models.dart';

class InvoiceViewDialog extends StatefulWidget {
  final InvoiceModel invoice;

  const InvoiceViewDialog({super.key, required this.invoice});

  static Future<void> show(BuildContext context, {required InvoiceModel invoice}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => InvoiceViewDialog(invoice: invoice),
    );
  }

  @override
  State<InvoiceViewDialog> createState() => _InvoiceViewDialogState();
}

class _InvoiceViewDialogState extends State<InvoiceViewDialog> {
  bool _isGeneratingPdf = false;
  bool _isSharing = false;

  String _buildInvoiceText() {
    final inv = widget.invoice;
    final dateStr =
        '${inv.issueDate.day}/${inv.issueDate.month}/${inv.issueDate.year} ${inv.issueDate.hour.toString().padLeft(2, '0')}:${inv.issueDate.minute.toString().padLeft(2, '0')}';
    return '''
══════════════════════════════
       ShramSetu Tax Receipt
══════════════════════════════
Invoice No : ${inv.invoiceNumber}
Date & Time: $dateStr
Status     : ${inv.paymentStatus.toUpperCase()}

BILLED TO (Customer)
  ${inv.customerName}
  ${inv.customerPhone ?? ''}
  ${inv.serviceAddress}

SERVICE PROVIDER (Artisan)
  ${inv.artisanName}
  ${inv.tradeName} • Union Verified

SERVICE CHARGES
  ${inv.tradeName} Labor      ₹${inv.baseAmount.toStringAsFixed(2)}
  Co-op Welfare Cess (3%)    ₹${inv.welfareCessAmount.toStringAsFixed(2)}
  GST (18%)                  ₹${inv.gstAmount.toStringAsFixed(2)}
──────────────────────────────
  TOTAL PAID                 ₹${inv.totalAmount.toStringAsFixed(2)}
══════════════════════════════
Payment Mode : ${inv.paymentMode.toUpperCase()}
${inv.razorpayPaymentId != null && inv.razorpayPaymentId!.isNotEmpty ? 'Transaction  : ${inv.razorpayPaymentId}' : ''}
Escrow Status: ${inv.escrowStatus}

Computer-generated cooperative receipt
ShramSetu Federation Gateway • 0% Platform Commission
''';
  }

  Future<pw.Document> _buildPdf() async {
    final inv = widget.invoice;

    pw.Font? regularFont;
    pw.Font? boldFont;
    bool supportsUnicode = false;
    try {
      regularFont = await PdfGoogleFonts.notoSansRegular().timeout(const Duration(seconds: 4));
      boldFont = await PdfGoogleFonts.notoSansBold().timeout(const Duration(seconds: 4));
      supportsUnicode = true;
    } catch (_) {
      supportsUnicode = false;
    }

    final currency = supportsUnicode ? '₹' : 'Rs. ';
    final bullet = supportsUnicode ? '•' : '-';
    final pdf = pw.Document(
      theme: supportsUnicode && regularFont != null && boldFont != null
          ? pw.ThemeData.withFont(base: regularFont, bold: boldFont)
          : null,
    );

    final dateStr =
        '${inv.issueDate.day}/${inv.issueDate.month}/${inv.issueDate.year}  '
        '${inv.issueDate.hour.toString().padLeft(2, '0')}:${inv.issueDate.minute.toString().padLeft(2, '0')}';

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (pw.Context ctx) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Header
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'ShramSetu',
                        style: pw.TextStyle(
                          fontSize: 22,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex('0B2545'),
                        ),
                      ),
                      pw.Text(
                        inv.federationName ?? 'Labour Cooperative Federation',
                        style: const pw.TextStyle(fontSize: 10),
                      ),
                      pw.Text(
                        'Reg: ${inv.federationRegNumber ?? 'MH-COOP-VERIFIED'}',
                        style: pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
                      ),
                    ],
                  ),
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: pw.BoxDecoration(
                      color: inv.isPaid ? PdfColor.fromHex('D1FAE5') : PdfColor.fromHex('FEE2E2'),
                      borderRadius: pw.BorderRadius.circular(6),
                    ),
                    child: pw.Text(
                      inv.paymentStatus.toUpperCase(),
                      style: pw.TextStyle(
                        fontSize: 11,
                        fontWeight: pw.FontWeight.bold,
                        color: inv.isPaid ? PdfColor.fromHex('059669') : PdfColor.fromHex('DC2626'),
                      ),
                    ),
                  ),
                ],
              ),
              pw.Divider(height: 20, color: PdfColors.grey400),

              // Invoice meta
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                    pw.Text('INVOICE NO', style: pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
                    pw.Text(inv.invoiceNumber, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                  ]),
                  pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
                    pw.Text('DATE & TIME', style: pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
                    pw.Text(dateStr, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                  ]),
                ],
              ),
              pw.SizedBox(height: 16),

              // Parties
              pw.Container(
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('F7F9FC'),
                  borderRadius: pw.BorderRadius.circular(8),
                  border: pw.Border.all(color: PdfColor.fromHex('E2E8F0')),
                ),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                        pw.Text(
                          'BILLED TO (CUSTOMER)',
                          style: pw.TextStyle(fontSize: 9, color: PdfColors.grey600, fontWeight: pw.FontWeight.bold),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(inv.customerName, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                        if (inv.customerPhone != null && inv.customerPhone!.isNotEmpty)
                          pw.Text(inv.customerPhone!, style: const pw.TextStyle(fontSize: 10)),
                        pw.Text(inv.serviceAddress, style: const pw.TextStyle(fontSize: 10), maxLines: 2),
                      ]),
                    ),
                    pw.SizedBox(width: 10),
                    pw.Expanded(
                      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                        pw.Text(
                          'SERVICE PROVIDER (ARTISAN)',
                          style: pw.TextStyle(fontSize: 9, color: PdfColors.grey600, fontWeight: pw.FontWeight.bold),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(inv.artisanName, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                        pw.Text(inv.tradeName, style: const pw.TextStyle(fontSize: 10)),
                        pw.Text(
                          'Union Member Verified',
                          style: pw.TextStyle(fontSize: 9, color: PdfColor.fromHex('059669'), fontWeight: pw.FontWeight.bold),
                        ),
                      ]),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 16),

              // Line items
              pw.Text(
                'SERVICE CHARGES BREAKDOWN',
                style: pw.TextStyle(fontSize: 10, letterSpacing: 0.5, color: PdfColors.grey600),
              ),
              pw.SizedBox(height: 8),
              _pdfLineItem('${inv.tradeName} Professional Labor', '$currency${inv.baseAmount.toStringAsFixed(2)}'),
              _pdfLineItem(
                'Co-op Worker Welfare Cess (3%)',
                '$currency${inv.welfareCessAmount.toStringAsFixed(2)}',
                subtitle: 'Contribution to partner emergency reserve & health fund',
              ),
              _pdfLineItem('GST (18%)', '$currency${inv.gstAmount.toStringAsFixed(2)}'),
              pw.Divider(color: PdfColors.grey400),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'TOTAL AMOUNT PAID',
                    style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('0B2545')),
                  ),
                  pw.Text(
                    '$currency${inv.totalAmount.toStringAsFixed(2)}',
                    style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('0B2545')),
                  ),
                ],
              ),
              pw.SizedBox(height: 14),

              // Payment details
              pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColor.fromHex('E2E8F0')),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Column(
                  children: [
                    pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
                      pw.Text('Payment Mode:', style: const pw.TextStyle(fontSize: 11)),
                      pw.Text(inv.paymentMode.toUpperCase(), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
                    ]),
                    if (inv.razorpayPaymentId != null && inv.razorpayPaymentId!.isNotEmpty) ...[
                      pw.SizedBox(height: 4),
                      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
                        pw.Text('Transaction Ref:', style: const pw.TextStyle(fontSize: 11)),
                        pw.Text(inv.razorpayPaymentId!, style: const pw.TextStyle(fontSize: 10)),
                      ]),
                    ],
                    pw.SizedBox(height: 4),
                    pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
                      pw.Text('Escrow Protection:', style: const pw.TextStyle(fontSize: 11)),
                      pw.Text(
                        inv.escrowStatus,
                        style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('059669')),
                      ),
                    ]),
                  ],
                ),
              ),
              pw.Spacer(),
              pw.Center(
                child: pw.Text(
                  'Computer-generated cooperative digital tax receipt $bullet ShramSetu Federation Gateway $bullet 0% Platform Commission',
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(fontSize: 8, color: PdfColors.grey500),
                ),
              ),
            ],
          );
        },
      ),
    );
    return pdf;
  }

  pw.Widget _pdfLineItem(String title, String amount, {String? subtitle}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 3),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Expanded(child: pw.Text(title, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold))),
          pw.Text(amount, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
        ]),
        if (subtitle != null)
          pw.Text(subtitle, style: pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
      ]),
    );
  }

  Future<void> _shareReceipt(BuildContext context) async {
    setState(() => _isSharing = true);
    final summary = _buildInvoiceText();
    try {
      final pdf = await _buildPdf();
      final bytes = await pdf.save();
      final safeInvoiceNo = widget.invoice.invoiceNumber.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final fileName = 'ShramSetu_Invoice_$safeInvoiceNo.pdf';

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'application/pdf', name: fileName)],
          text: summary,
          subject: 'ShramSetu Invoice ${widget.invoice.invoiceNumber}',
        ),
      );
    } catch (_) {
      try {
        await SharePlus.instance.share(
          ShareParams(
            text: summary,
            subject: 'ShramSetu Invoice ${widget.invoice.invoiceNumber}',
          ),
        );
      } catch (_) {
        await Clipboard.setData(ClipboardData(text: summary));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Invoice summary copied to clipboard!')),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  Future<void> _downloadPdf(BuildContext context) async {
    setState(() => _isGeneratingPdf = true);
    try {
      final pdf = await _buildPdf();
      final bytes = await pdf.save();
      final safeInvoiceNo = widget.invoice.invoiceNumber.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final fileName = 'ShramSetu_Invoice_$safeInvoiceNo.pdf';

      if (kIsWeb) {
        await Printing.sharePdf(
          bytes: bytes,
          filename: fileName,
          subject: 'ShramSetu Invoice ${widget.invoice.invoiceNumber}',
        );
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Downloaded $fileName'),
              backgroundColor: AppColors.primary,
            ),
          );
        }
        return;
      }

      final savedPath = await saveInvoicePdfToDevice(bytes, fileName);

      bool openedNativePreview = false;
      try {
        openedNativePreview = await Printing.layoutPdf(
          onLayout: (_) async => bytes,
          name: fileName,
        );
      } catch (_) {
        openedNativePreview = false;
      }

      if (!openedNativePreview && context.mounted) {
        if (savedPath != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Invoice PDF saved: $fileName'),
              backgroundColor: AppColors.primary,
            ),
          );
        } else {
          await SharePlus.instance.share(
            ShareParams(
              files: [XFile.fromData(bytes, mimeType: 'application/pdf', name: fileName)],
              subject: 'ShramSetu Invoice ${widget.invoice.invoiceNumber}',
            ),
          );
        }
      } else if (savedPath != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('PDF ready: $fileName'),
            backgroundColor: AppColors.primary,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not generate PDF: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isGeneratingPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      minChildSize: 0.6,
      maxChildSize: 0.96,
      builder: (ctx, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              // Drag handle
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 8),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.outlineVariant,
                    borderRadius: AppRadius.radiusFull,
                  ),
                ),
              ),

              // Title bar
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.receipt_long, color: AppColors.primary, size: 22),
                        const SizedBox(width: 8),
                        Text(
                          'Tax Invoice & Receipt',
                          style: AppTypography.titleMd.copyWith(fontWeight: FontWeight.bold, color: AppColors.primary),
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),

              // Printable Invoice Sheet
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.all(AppSpacing.marginMobile),
                  children: [
                    _buildInvoicePaper(context),
                  ],
                ),
              ),

              // Bottom Actions
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: AppColors.outlineVariant)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: _isSharing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.share_outlined, size: 18),
                        label: Text(_isSharing ? 'Sharing…' : 'Share Receipt'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusMd),
                        ),
                        onPressed: _isSharing ? null : () => _shareReceipt(context),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        icon: _isGeneratingPdf
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.picture_as_pdf_outlined, size: 18),
                        label: Text(_isGeneratingPdf ? 'Generating…' : 'Download PDF'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusMd),
                        ),
                        onPressed: _isGeneratingPdf ? null : () => _downloadPdf(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildInvoicePaper(BuildContext context) {
    final invoice = widget.invoice;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: AppRadius.radiusLg,
        border: Border.all(color: AppColors.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Cooperative Header
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('ShramSetu', style: AppTypography.titleMd.copyWith(fontWeight: FontWeight.w900, color: AppColors.primary)),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(color: AppColors.secondary, borderRadius: AppRadius.radiusSm),
                          child: const Text('SHRAMSETU PLUS UNION', style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      invoice.federationName ?? 'Labour Cooperative Federation',
                      style: AppTypography.bodySm.copyWith(fontWeight: FontWeight.bold, fontSize: 11),
                    ),
                    Text(
                      'Reg: ${invoice.federationRegNumber ?? 'MH-COOP-VERIFIED'}',
                      style: AppTypography.labelSm.copyWith(color: AppColors.outline, fontSize: 10),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: invoice.isPaid ? AppColors.secondaryFixed : AppColors.errorContainer,
                  borderRadius: AppRadius.radiusSm,
                ),
                child: Text(
                  invoice.paymentStatus.toUpperCase(),
                  style: TextStyle(
                    color: invoice.isPaid ? AppColors.secondary : AppColors.error,
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(),

          // Invoice & Booking meta
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('INVOICE NO', style: AppTypography.labelSm.copyWith(color: AppColors.outline, fontSize: 9)),
                  Text(invoice.invoiceNumber, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('DATE & TIME', style: AppTypography.labelSm.copyWith(color: AppColors.outline, fontSize: 9)),
                  Text(
                    '${invoice.issueDate.day}/${invoice.issueDate.month}/${invoice.issueDate.year} ${invoice.issueDate.hour.toString().padLeft(2, '0')}:${invoice.issueDate.minute.toString().padLeft(2, '0')}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Parties Grid
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceContainerLow,
              borderRadius: AppRadius.radiusMd,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('BILLED TO (CUSTOMER)', style: AppTypography.labelSm.copyWith(color: AppColors.outline, fontSize: 9, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 2),
                      Text(invoice.customerName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                      if (invoice.customerPhone != null && invoice.customerPhone!.isNotEmpty)
                        Text(invoice.customerPhone!, style: AppTypography.bodySm.copyWith(fontSize: 10, color: AppColors.onSurfaceVariant)),
                      const SizedBox(height: 2),
                      Text(invoice.serviceAddress, style: AppTypography.bodySm.copyWith(fontSize: 10, color: AppColors.onSurfaceVariant), maxLines: 2, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                Container(width: 1, height: 60, color: AppColors.outlineVariant, margin: const EdgeInsets.symmetric(horizontal: 10)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('SERVICE PROVIDER (ARTISAN)', style: AppTypography.labelSm.copyWith(color: AppColors.outline, fontSize: 9, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 2),
                      Text(invoice.artisanName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                      Text(invoice.tradeName, style: AppTypography.bodySm.copyWith(fontSize: 10, color: AppColors.onSurfaceVariant)),
                      Text('Union Member Verified', style: AppTypography.labelSm.copyWith(fontSize: 9, color: AppColors.secondary, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Line Items
          Text('SERVICE CHARGES BREAKDOWN', style: AppTypography.labelSm.copyWith(color: AppColors.outline, letterSpacing: 0.5, fontSize: 10)),
          const SizedBox(height: 8),
          _buildLineItem(
            '${invoice.tradeName} Professional Labor',
            '₹${invoice.baseAmount.toStringAsFixed(2)}',
          ),
          _buildLineItem(
            'Cooperative Worker Welfare Cess (3%)',
            '₹${invoice.welfareCessAmount.toStringAsFixed(2)}',
            subtitle: 'Direct contribution to partner emergency reserve & health fund',
          ),
          _buildLineItem(
            'Goods & Services Tax (18% GST)',
            '₹${invoice.gstAmount.toStringAsFixed(2)}',
          ),
          const Divider(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('TOTAL AMOUNT PAID', style: AppTypography.labelLg.copyWith(fontWeight: FontWeight.w900, color: AppColors.primary)),
              Text(
                '₹${invoice.totalAmount.toStringAsFixed(2)}',
                style: AppTypography.titleLg.copyWith(fontWeight: FontWeight.w900, color: AppColors.primary),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Payment & Escrow Status Box
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: AppRadius.radiusMd,
              border: Border.all(color: AppColors.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Payment Mode:', style: AppTypography.bodySm.copyWith(fontSize: 11)),
                    Text(invoice.paymentMode.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                  ],
                ),
                if (invoice.razorpayPaymentId != null && invoice.razorpayPaymentId!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Transaction Ref:', style: AppTypography.bodySm.copyWith(fontSize: 11)),
                      Text(invoice.razorpayPaymentId!, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10, fontFamily: 'monospace')),
                    ],
                  ),
                ],
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Escrow Protection:', style: AppTypography.bodySm.copyWith(fontSize: 11)),
                    Row(
                      children: [
                        const Icon(Icons.shield_outlined, size: 14, color: AppColors.secondary),
                        const SizedBox(width: 4),
                        Text(
                          invoice.escrowStatus,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: AppColors.secondary),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Disclaimer
          Center(
            child: Text(
              'This is a computer-generated cooperative digital tax receipt issued by ShramSetu Federation Gateway in Razorpay TEST mode. 0% platform commissions deducted.',
              textAlign: TextAlign.center,
              style: AppTypography.labelSm.copyWith(color: AppColors.outline, fontSize: 9),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLineItem(String title, String amount, {String? subtitle}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(title, style: AppTypography.bodySm.copyWith(fontWeight: FontWeight.w600, fontSize: 12)),
              ),
              Text(amount, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
            ],
          ),
          if (subtitle != null)
            Text(subtitle, style: AppTypography.labelSm.copyWith(color: AppColors.outline, fontSize: 9)),
        ],
      ),
    );
  }
}
