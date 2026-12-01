import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../features/worker/data/models/worker_models.dart';
import '../models/insurance_models.dart';

class EarningsSlipPayoutItem {
  final String title;
  final String bookingId;
  final String subtitle;
  final double amount;
  final DateTime date;

  const EarningsSlipPayoutItem({
    required this.title,
    required this.bookingId,
    required this.subtitle,
    required this.amount,
    required this.date,
  });
}

/// Generates & exports GST and Union Welfare compliant Tax & Earnings Slips (PDF).
class WorkerEarningsSlipService {
  static const PdfColor _navy = PdfColor.fromInt(0xFF0D3557);
  static const PdfColor _orange = PdfColor.fromInt(0xFFF58220);
  static const PdfColor _lightBg = PdfColor.fromInt(0xFFF5F7FA);
  static const PdfColor _border = PdfColor.fromInt(0xFFD9E1E8);
  static const PdfColor _muted = PdfColor.fromInt(0xFF5A6877);
  static const PdfColor _green = PdfColor.fromInt(0xFF16803B);

  static String _sanitizeAscii(String raw) {
    return raw
        .replaceAll('₹', 'Rs. ')
        .replaceAll('•', '|')
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('✓', '[OK]')
        .replaceAll(RegExp(r'[^\x20-\x7E\n]'), ' ')
        .trim();
  }

  static String _fmtDate(DateTime d) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final day = d.day.toString().padLeft(2, '0');
    return '$day ${months[d.month - 1]} ${d.year}';
  }

  static Future<Uint8List> buildEarningsSlipPdf({
    required WorkerProfile worker,
    required String periodLabel,
    required double periodEarnings,
    required int periodJobsCount,
    required List<EarningsSlipPayoutItem> items,
    WorkerInsuranceModel? insurance,
    Map<String, dynamic>? toolLoan,
    DateTime? generatedAt,
  }) async {
    final doc = pw.Document();
    final now = generatedAt ?? DateTime.now();
    final workerCode = worker.formattedWorkerId;
    final dateTag = '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final slipId = 'SLIP-$workerCode-$dateTag';
    final double cessReserve = periodEarnings * 0.02;
    final double netArtisanCredit = periodEarnings; // Welfare cess matched/reserved by Cooperative Pool

    final insStatus = insurance == null
        ? 'Not Applied'
        : insurance.isApproved
            ? 'Active (${insurance.policyNumber})'
            : insurance.status.toDbString();

    final loanStatus = toolLoan == null
        ? 'Eligible up to Rs. 20,000 (0% Interest)'
        : 'Rs. ${(double.tryParse(toolLoan['amount']?.toString() ?? '0') ?? 0).toStringAsFixed(0)} - ${(toolLoan['status']?.toString() ?? 'PENDING').toUpperCase()}';

    final bankInfo = worker.hasBankDetails
        ? '${_sanitizeAscii(worker.bankName ?? 'Bank')} (${_sanitizeAscii(worker.maskedAccountNumber)}, IFSC: ${_sanitizeAscii(worker.ifscCode ?? '-')}) - ${worker.bankVerified ? 'VERIFIED' : _sanitizeAscii(worker.bankVerificationStatus)}'
        : 'Not Provided';

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) => [
          // Header banner
          pw.Container(
            padding: const pw.EdgeInsets.all(16),
            decoration: const pw.BoxDecoration(
              color: _navy,
              borderRadius: pw.BorderRadius.all(pw.Radius.circular(10)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.RichText(
                      text: pw.TextSpan(
                        children: [
                          pw.TextSpan(
                            text: 'Shram',
                            style: pw.TextStyle(color: PdfColors.white, fontSize: 20, fontWeight: pw.FontWeight.bold),
                          ),
                          pw.TextSpan(
                            text: 'Setu',
                            style: pw.TextStyle(color: _orange, fontSize: 20, fontWeight: pw.FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                    pw.SizedBox(height: 3),
                    pw.Text(
                      'TAX, EARNINGS & UNION WELFARE STATEMENT',
                      style: pw.TextStyle(color: PdfColors.white, fontSize: 10, fontWeight: pw.FontWeight.bold),
                    ),
                    pw.Text(
                      'GST & Cooperative Labour Welfare Compliant Record',
                      style: const pw.TextStyle(color: PdfColor.fromInt(0xFFCFD8E3), fontSize: 8.5),
                    ),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'Slip ID: ${_sanitizeAscii(slipId)}',
                      style: pw.TextStyle(color: _orange, fontSize: 9.5, fontWeight: pw.FontWeight.bold),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      'Generated: ${_fmtDate(now)}',
                      style: const pw.TextStyle(color: PdfColors.white, fontSize: 8.5),
                    ),
                    pw.Text(
                      'Period: ${_sanitizeAscii(periodLabel)}',
                      style: const pw.TextStyle(color: PdfColor.fromInt(0xFFCFD8E3), fontSize: 8.5),
                    ),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 14),

          // Artisan & Payout Details Card
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              color: _lightBg,
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
              border: pw.Border.all(color: _border),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'ARTISAN & COOPERATIVE DETAILS',
                  style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: _navy),
                ),
                pw.SizedBox(height: 8),
                _kvRow('Artisan Name', _sanitizeAscii(worker.name)),
                _kvRow('Official Worker ID', _sanitizeAscii(workerCode)),
                _kvRow('Trade / Skill', _sanitizeAscii(worker.trade ?? worker.primarySkill ?? (worker.skills.isNotEmpty ? worker.skills.first : 'Skilled Trade'))),
                _kvRow('Cooperative Federation', _sanitizeAscii(worker.guildName)),
                _kvRow('Payout Bank Account', bankInfo),
              ],
            ),
          ),
          pw.SizedBox(height: 12),

          // Tax & Welfare Summary Grid
          pw.Row(
            children: [
              _summaryBox('Gross Settled Payout', 'Rs. ${periodEarnings.toStringAsFixed(2)}', '$periodJobsCount settled job(s)'),
              pw.SizedBox(width: 8),
              _summaryBox('Welfare Cess (2%)', 'Rs. ${cessReserve.toStringAsFixed(2)}', 'Union Emergency Reserve'),
              pw.SizedBox(width: 8),
              _summaryBox('GST / TDS Withheld', 'Rs. 0.00', 'Exempt Artisan Coop Rate'),
              pw.SizedBox(width: 8),
              _summaryBox('Net Bank Credit', 'Rs. ${netArtisanCredit.toStringAsFixed(2)}', 'Direct Federation Transfer'),
            ],
          ),
          pw.SizedBox(height: 12),

          // Union Welfare Compliance Status
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
              border: pw.Border.all(color: _border),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'UNION WELFARE & BENEFIT ENTITLEMENTS',
                  style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: _navy),
                ),
                pw.SizedBox(height: 6),
                _kvRow('Group Health & Accident Cover', _sanitizeAscii(insStatus)),
                _kvRow('Tool Upgrade Loan Status', _sanitizeAscii(loanStatus)),
                _kvRow('Micro-Pension (PMSYM)', 'Rs. 100/mo matched 1:1 by Central Union Subsidy'),
              ],
            ),
          ),
          pw.SizedBox(height: 14),

          // Itemized Payouts Table
          pw.Text(
            'SETTLED PAYOUT TRANSACTIONS (${items.length})',
            style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: _navy),
          ),
          pw.SizedBox(height: 6),
          if (items.isEmpty)
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(14),
              decoration: pw.BoxDecoration(
                color: _lightBg,
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
                border: pw.Border.all(color: _border),
              ),
              child: pw.Text(
                'No settled job payouts were recorded for the selected period.',
                style: const pw.TextStyle(fontSize: 9.5, color: _muted),
              ),
            )
          else
            pw.TableHelper.fromTextArray(
              border: pw.TableBorder.all(color: _border, width: 0.6),
              headerDecoration: const pw.BoxDecoration(color: _navy),
              headerStyle: pw.TextStyle(color: PdfColors.white, fontSize: 8.5, fontWeight: pw.FontWeight.bold),
              cellStyle: const pw.TextStyle(fontSize: 8.5, color: PdfColors.black),
              cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              columnWidths: {
                0: const pw.FlexColumnWidth(1.4),
                1: const pw.FlexColumnWidth(1.6),
                2: const pw.FlexColumnWidth(3.4),
                3: const pw.FlexColumnWidth(1.4),
              },
              headers: const ['Date', 'Reference', 'Settlement & UTR Details', 'Amount'],
              data: items.map((item) {
                return [
                  _fmtDate(item.date),
                  _sanitizeAscii(item.title),
                  _sanitizeAscii(item.subtitle.replaceAll('\n', ' | ')),
                  'Rs. ${item.amount.toStringAsFixed(2)}',
                ];
              }).toList(),
            ),
          pw.SizedBox(height: 16),

          // Compliance Declaration & Footer
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.all(10),
            decoration: const pw.BoxDecoration(
              color: _orange,
              borderRadius: pw.BorderRadius.all(pw.Radius.circular(6)),
            ),
            child: pw.Text(
              'TRUST | SKILL | SERVICE - Official Digital Earnings & Tax Statement issued by ShramSetu Cooperative Federation.',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(color: PdfColors.white, fontSize: 8.5, fontWeight: pw.FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    return doc.save();
  }

  static pw.Widget _kvRow(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 155,
            child: pw.Text(label, style: const pw.TextStyle(fontSize: 8.5, color: _muted)),
          ),
          pw.Expanded(
            child: pw.Text(
              value,
              style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.black),
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _summaryBox(String title, String value, String sub) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(
          color: PdfColors.white,
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
          border: pw.Border.all(color: _border),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(title, style: const pw.TextStyle(fontSize: 7.5, color: _muted)),
            pw.SizedBox(height: 3),
            pw.Text(value, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: _green)),
            pw.SizedBox(height: 2),
            pw.Text(sub, style: const pw.TextStyle(fontSize: 7, color: _muted)),
          ],
        ),
      ),
    );
  }

  static Future<String> downloadOrPrintSlip({
    required WorkerProfile worker,
    required String periodLabel,
    required double periodEarnings,
    required int periodJobsCount,
    required List<EarningsSlipPayoutItem> items,
    WorkerInsuranceModel? insurance,
    Map<String, dynamic>? toolLoan,
  }) async {
    final bytes = await buildEarningsSlipPdf(
      worker: worker,
      periodLabel: periodLabel,
      periodEarnings: periodEarnings,
      periodJobsCount: periodJobsCount,
      items: items,
      insurance: insurance,
      toolLoan: toolLoan,
    );
    final now = DateTime.now();
    final safeCode = worker.formattedWorkerId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final fileName = 'ShramSetu_Earnings_Slip_${safeCode}_${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}.pdf';

    if (kIsWeb) {
      await Printing.sharePdf(
        bytes: bytes,
        filename: fileName,
        subject: 'ShramSetu Tax & Earnings Slip (${worker.formattedWorkerId})',
      );
      return fileName;
    }

    bool laidOut = false;
    try {
      laidOut = await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: fileName,
      );
    } catch (_) {
      laidOut = false;
    }
    if (!laidOut) {
      await Printing.sharePdf(
        bytes: bytes,
        filename: fileName,
        subject: 'ShramSetu Tax & Earnings Slip (${worker.formattedWorkerId})',
      );
    }
    return fileName;
  }
}
