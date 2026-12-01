import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../features/worker/data/models/worker_models.dart';
import 'worker_photo_crop_service.dart';

/// Generates, downloads, and prints official two-sided ShramSetu Worker Identity Cards
/// using standard ISO/IEC 7810 ID-1 (PAN Card) dimensions (85.60 mm x 53.98 mm)
/// and uniform 4:5 portrait photo cropping for every worker.
class WorkerIdCardExportService {
  static const double panCardWidthMm = 85.60;
  static const double panCardHeightMm = 53.98;
  static const double panCardWidthPt = panCardWidthMm * PdfPageFormat.mm;
  static const double panCardHeightPt = panCardHeightMm * PdfPageFormat.mm;
  static const double idPhotoWidthMm = 18.0;
  static const double idPhotoHeightMm = 22.5; // Exact 4:5 (0.80) ratio
  static final PdfPageFormat panCardPageFormat = PdfPageFormat(panCardWidthPt, panCardHeightPt);

  static const PdfColor _navy = PdfColor.fromInt(0xFF0D3557);
  static const PdfColor _orange = PdfColor.fromInt(0xFFF58220);
  static const PdfColor _textDark = PdfColor.fromInt(0xFF263445);
  static const PdfColor _verifiedBg = PdfColor.fromInt(0xFFE5F6E9);
  static const PdfColor _verifiedText = PdfColor.fromInt(0xFF16803B);
  static const PdfColor _pendingBg = PdfColor.fromInt(0xFFFFF3E0);
  static const PdfColor _pendingText = PdfColor.fromInt(0xFFE65100);

  static String formatIssueDate(DateTime? dt) {
    final d = dt ?? DateTime.now();
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${months[(d.month - 1).clamp(0, 11)]} ${d.year}';
  }

  static Future<pw.MemoryImage?> _tryLoadLogo() async {
    try {
      final data = await rootBundle.load('assets/images/logo.jpg');
      return pw.MemoryImage(data.buffer.asUint8List());
    } catch (_) {
      return null;
    }
  }

  static Future<pw.MemoryImage?> _tryLoadNetworkPhoto(String url) async {
    if (!url.startsWith('http')) return null;
    try {
      final resp = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 2));
      if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
        final croppedBytes = WorkerPhotoCropService.cropToIdCardRatio(resp.bodyBytes);
        return pw.MemoryImage(croppedBytes);
      }
    } catch (_) {}
    return null;
  }

  /// Generates printable & downloadable Front + Back PDF bytes at exact PAN card dimensions
  /// (85.60 mm x 53.98 mm, ISO/IEC 7810 ID-1) with uniform 4:5 portrait photo cropping.
  static Future<Uint8List> buildIdCardPdfBytes(
    WorkerProfile worker, {
    bool fetchRemotePhoto = true,
  }) async {
    final doc = pw.Document(
      title: 'ShramSetu Worker ID Card - ${worker.formattedWorkerId}',
      author: 'ShramSetu Cooperative Platform',
    );

    final logoImg = await _tryLoadLogo();
    final photoImg = fetchRemotePhoto ? await _tryLoadNetworkPhoto(worker.profileImage) : null;

    final formattedId = worker.formattedWorkerId;
    final trade = worker.trade?.isNotEmpty == true
        ? worker.trade!
        : (worker.skills.isNotEmpty ? worker.skills.first : 'Skilled Service');
    final primarySkill = worker.primarySkill?.isNotEmpty == true
        ? worker.primarySkill!
        : (worker.skills.isNotEmpty ? worker.skills.join(', ') : trade);
    final areaText = worker.serviceAreas.isNotEmpty
        ? worker.serviceAreas.join(', ')
        : (worker.serviceLocation.isNotEmpty ? worker.serviceLocation : (worker.city ?? 'India'));
    final memberSince = formatIssueDate(worker.registeredAt);
    final verificationText = worker.isVerified ? 'KYC, Skill & Federation Verified' : worker.verificationStatus.label;

    // Page 1: Exact PAN card size (85.60 mm x 53.98 mm) - FRONT SIDE
    doc.addPage(
      pw.Page(
        pageFormat: panCardPageFormat,
        margin: pw.EdgeInsets.zero,
        build: (ctx) => _buildPdfFrontCard(
          worker: worker,
          logoImg: logoImg,
          photoImg: photoImg,
          formattedId: formattedId,
          trade: trade,
          memberSince: memberSince,
        ),
      ),
    );

    // Page 2: Exact PAN card size (85.60 mm x 53.98 mm) - BACK SIDE
    doc.addPage(
      pw.Page(
        pageFormat: panCardPageFormat,
        margin: pw.EdgeInsets.zero,
        build: (ctx) => _buildPdfBackCard(
          worker: worker,
          logoImg: logoImg,
          primarySkill: primarySkill,
          areaText: areaText,
          verificationText: verificationText,
        ),
      ),
    );

    return doc.save();
  }

  static pw.Widget _buildPdfFrontCard({
    required WorkerProfile worker,
    required pw.MemoryImage? logoImg,
    required pw.MemoryImage? photoImg,
    required String formattedId,
    required String trade,
    required String memberSince,
  }) {
    final isVerified = worker.isVerified;
    const double photoW = idPhotoWidthMm * PdfPageFormat.mm;
    const double photoH = idPhotoHeightMm * PdfPageFormat.mm;
    const double qrSize = 15.8 * PdfPageFormat.mm;

    return pw.Container(
      width: panCardWidthPt,
      height: panCardHeightPt,
      decoration: const pw.BoxDecoration(color: PdfColors.white),
      child: pw.Column(
        children: [
          pw.Container(
            height: 8.6 * PdfPageFormat.mm,
            padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            color: _navy,
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Row(
                  children: [
                    if (logoImg != null) ...[
                      pw.Container(
                        width: 14,
                        height: 14,
                        decoration: pw.BoxDecoration(
                          color: PdfColors.white,
                          borderRadius: pw.BorderRadius.circular(3),
                        ),
                        padding: const pw.EdgeInsets.all(1),
                        child: pw.Image(logoImg),
                      ),
                      pw.SizedBox(width: 4),
                    ],
                    pw.RichText(
                      text: pw.TextSpan(
                        children: [
                          pw.TextSpan(
                            text: 'Shram',
                            style: pw.TextStyle(color: PdfColors.white, fontSize: 10, fontWeight: pw.FontWeight.bold),
                          ),
                          pw.TextSpan(
                            text: 'Setu',
                            style: pw.TextStyle(color: _orange, fontSize: 10, fontWeight: pw.FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                pw.Text(
                  'WORKER IDENTITY CARD',
                  style: pw.TextStyle(color: PdfColors.white, fontSize: 6.2, fontWeight: pw.FontWeight.bold),
                ),
              ],
            ),
          ),
          pw.Expanded(
            child: pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 5),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  // Uniform 4:5 portrait photo container
                  pw.Container(
                    width: photoW,
                    height: photoH,
                    decoration: pw.BoxDecoration(
                      color: PdfColors.grey200,
                      borderRadius: pw.BorderRadius.circular(4),
                      border: pw.Border.all(color: PdfColors.grey400, width: 0.6),
                    ),
                    child: photoImg != null
                        ? pw.ClipRRect(
                            horizontalRadius: 4,
                            verticalRadius: 4,
                            child: pw.Image(photoImg, width: photoW, height: photoH, fit: pw.BoxFit.cover),
                          )
                        : pw.Center(
                            child: pw.Text(
                              worker.name.isNotEmpty ? worker.name[0].toUpperCase() : 'W',
                              style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: _navy),
                            ),
                          ),
                  ),
                  pw.SizedBox(width: 6),
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      mainAxisAlignment: pw.MainAxisAlignment.center,
                      children: [
                        pw.Text(
                          worker.name,
                          maxLines: 1,
                          overflow: pw.TextOverflow.clip,
                          style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _navy),
                        ),
                        pw.SizedBox(height: 2),
                        pw.Container(
                          padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
                          decoration: pw.BoxDecoration(
                            color: isVerified ? _verifiedBg : _pendingBg,
                            borderRadius: pw.BorderRadius.circular(5),
                          ),
                          child: pw.Text(
                            isVerified ? 'VERIFIED WORKER' : worker.verificationStatus.label.toUpperCase(),
                            style: pw.TextStyle(
                              fontSize: 5.0,
                              fontWeight: pw.FontWeight.bold,
                              color: isVerified ? _verifiedText : _pendingText,
                            ),
                          ),
                        ),
                        pw.SizedBox(height: 3.5),
                        _pdfMetaLine('Trade:', trade),
                        _pdfMetaLine('ID:', formattedId),
                        _pdfMetaLine('Fed:', worker.guildName),
                        _pdfMetaLine('Issued:', memberSince),
                      ],
                    ),
                  ),
                  pw.SizedBox(width: 4),
                  pw.Column(
                    mainAxisAlignment: pw.MainAxisAlignment.center,
                    children: [
                      pw.Container(
                        padding: const pw.EdgeInsets.all(2),
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
                          borderRadius: pw.BorderRadius.circular(3),
                        ),
                        child: pw.BarcodeWidget(
                          barcode: pw.Barcode.qrCode(errorCorrectLevel: pw.BarcodeQRCorrectionLevel.high),
                          data: worker.publicVerificationUrl,
                          width: qrSize,
                          height: qrSize,
                          color: _navy,
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        'SCAN TO VERIFY',
                        style: pw.TextStyle(fontSize: 4.5, fontWeight: pw.FontWeight.bold, color: _navy),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          pw.Container(
            width: double.infinity,
            height: 4.8 * PdfPageFormat.mm,
            color: _orange,
            child: pw.Center(
              child: pw.Text(
                'TRUST  |  SKILL  |  SERVICE',
                style: pw.TextStyle(color: PdfColors.white, fontSize: 5.5, fontWeight: pw.FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildPdfBackCard({
    required WorkerProfile worker,
    required pw.MemoryImage? logoImg,
    required String primarySkill,
    required String areaText,
    required String verificationText,
  }) {
    return pw.Container(
      width: panCardWidthPt,
      height: panCardHeightPt,
      decoration: const pw.BoxDecoration(color: PdfColors.white),
      child: pw.Column(
        children: [
          pw.Container(
            height: 8.2 * PdfPageFormat.mm,
            padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            color: _navy,
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Text(
                  'WORKER DETAILS & VERIFICATION',
                  style: pw.TextStyle(color: PdfColors.white, fontSize: 6.5, fontWeight: pw.FontWeight.bold),
                ),
                pw.Text(
                  worker.formattedWorkerId,
                  style: pw.TextStyle(color: _orange, fontSize: 6.5, fontWeight: pw.FontWeight.bold),
                ),
              ],
            ),
          ),
          pw.Expanded(
            child: pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      _pdfMetaLine('Primary Skill:', primarySkill),
                      _pdfMetaLine('Experience:', worker.experience),
                      _pdfMetaLine('Service Area:', areaText),
                      _pdfMetaLine('Verification:', verificationText),
                    ],
                  ),
                  pw.Divider(color: PdfColors.grey300, height: 4),
                  pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Expanded(
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(
                              'Terms & Verification',
                              style: pw.TextStyle(fontSize: 5.8, fontWeight: pw.FontWeight.bold, color: _navy),
                            ),
                            pw.SizedBox(height: 1.5),
                            pw.Text(
                              '- Issued by ShramSetu & ${worker.guildName}. Valid only for active cooperative workers.',
                              maxLines: 2,
                              style: const pw.TextStyle(fontSize: 4.8, color: _textDark),
                            ),
                            pw.Text(
                              '- Verify live at ${worker.publicVerificationUrl}',
                              maxLines: 1,
                              style: const pw.TextStyle(fontSize: 4.6, color: _navy),
                            ),
                          ],
                        ),
                      ),
                      if (logoImg != null) ...[
                        pw.SizedBox(width: 6),
                        pw.Image(logoImg, width: 20, height: 20),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
          pw.Container(
            width: double.infinity,
            height: 4.8 * PdfPageFormat.mm,
            color: _orange,
            child: pw.Center(
              child: pw.Text(
                'LOCAL SKILLED SERVICES  |  COOPERATIVE NETWORK',
                style: pw.TextStyle(color: PdfColors.white, fontSize: 5.5, fontWeight: pw.FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _pdfMetaLine(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 1.5),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 36,
            child: pw.Text(label, style: const pw.TextStyle(fontSize: 5.2, color: PdfColors.grey700)),
          ),
          pw.Expanded(
            child: pw.Text(
              value,
              maxLines: 1,
              overflow: pw.TextOverflow.clip,
              style: pw.TextStyle(fontSize: 5.4, fontWeight: pw.FontWeight.bold, color: _textDark),
            ),
          ),
        ],
      ),
    );
  }

  /// Opens browser download or mobile share dialog for the PDF ID Card.
  static Future<void> downloadIdCardPdf(WorkerProfile worker) async {
    final bytes = await buildIdCardPdfBytes(worker);
    await Printing.sharePdf(
      bytes: bytes,
      filename: '${worker.formattedWorkerId}-Worker-ID.pdf',
    );
  }

  /// Opens native print / save-to-PDF preview for the ID card.
  static Future<void> printOrSaveIdCardPdf(WorkerProfile worker) async {
    await Printing.layoutPdf(
      name: '${worker.formattedWorkerId}-Worker-ID',
      onLayout: (_) => buildIdCardPdfBytes(worker),
    );
  }

  /// Builds the exact printable HTML template populated from live worker DB fields.
  static String buildPrintableHtmlCard(WorkerProfile worker) {
    const htmlEsc = HtmlEscape();
    final name = htmlEsc.convert(worker.name);
    final id = htmlEsc.convert(worker.formattedWorkerId);
    final trade = htmlEsc.convert(
      worker.trade?.isNotEmpty == true
          ? worker.trade!
          : (worker.skills.isNotEmpty ? worker.skills.first : 'Skilled Artisan'),
    );
    final fed = htmlEsc.convert(worker.guildName);
    final issueDate = htmlEsc.convert(formatIssueDate(worker.registeredAt));
    final skill = htmlEsc.convert(
      worker.primarySkill?.isNotEmpty == true
          ? worker.primarySkill!
          : (worker.skills.isNotEmpty ? worker.skills.join(', ') : trade),
    );
    final exp = htmlEsc.convert(worker.experience);
    final area = htmlEsc.convert(
      worker.serviceAreas.isNotEmpty ? worker.serviceAreas.join(', ') : worker.serviceLocation,
    );
    final status = htmlEsc.convert(worker.isVerified ? 'KYC, Skill & Federation Verified' : worker.verificationStatus.label);
    final badgeText = worker.isVerified ? '✓ VERIFIED WORKER' : htmlEsc.convert(worker.verificationStatus.label.toUpperCase());
    final photo = htmlEsc.convert(worker.profileImage);
    final verifyUrlJson = jsonEncode(worker.publicVerificationUrl);

    return '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>ShramSetu Worker ID - $id</title>
<script src="https://cdnjs.cloudflare.com/ajax/libs/qrcodejs/1.0.0/qrcode.min.js"></script>
<style>
:root { --navy: #0D3557; --orange: #F58220; }
body { font-family: Arial, sans-serif; background: #f2f4f7; padding: 25px; }
.cards { display: flex; flex-wrap: wrap; gap: 25px; justify-content: center; }
.id-card { width: 85.6mm; height: 53.98mm; background: white; border-radius: 3mm; overflow: hidden; box-shadow: 0 5px 20px #0002; border: 1px solid #ddd; display: flex; flex-direction: column; }
.header { background: var(--navy); color: white; padding: 2.2mm 3.2mm; font-size: 11px; font-weight: bold; }
.header span { color: var(--orange); }
.content { display: flex; align-items: center; gap: 3mm; padding: 2.8mm 3mm; flex: 1; }
.photo { width: 18mm; height: 22.5mm; aspect-ratio: 4 / 5; border-radius: 2mm; object-fit: cover; object-position: center 22%; background: #eee; flex-shrink: 0; }
.details { flex: 1; font-size: 7.5px; line-height: 1.45; color: #263445; overflow: hidden; }
.name { font-size: 10px; font-weight: bold; color: var(--navy); }
.verified { display: inline-block; background: #e5f6e9; color: #16803b; padding: 1px 5px; border-radius: 10px; font-size: 6.5px; font-weight: bold; }
.qr { width: 17mm; text-align: center; font-size: 6px; color: var(--navy); flex-shrink: 0; }
.footer { background: var(--orange); color: white; padding: 1.4mm; text-align: center; font-weight: bold; font-size: 7px; }
.back-content { padding: 2.8mm 3.2mm; font-size: 7.2px; line-height: 1.45; color: #263445; flex: 1; }
@page { size: 85.6mm 53.98mm; margin: 0; }
@media print { body { background: white; padding: 0; margin: 0; } button { display: none; } .cards { display: block; } .id-card { box-shadow: none; border: none; page-break-after: always; } }
</style>
</head>
<body>
<div class="cards">
  <div class="id-card">
    <div class="header">Shram<span>Setu</span><small style="float:right;font-size:14px">WORKER ID CARD</small></div>
    <div class="content">
      <img class="photo" src="$photo" alt="Worker photo" />
      <div class="details">
        <div class="name">$name</div>
        <p><span class="verified">$badgeText</span></p>
        <div>Worker ID: <b>$id</b></div>
        <div>Trade: <b>$trade</b></div>
        <div>Federation: <b>$fed</b></div>
        <div>Member Since: <b>$issueDate</b></div>
      </div>
      <div class="qr"><div id="qrcode"></div><b>SCAN TO VERIFY</b></div>
    </div>
    <div class="footer">TRUST • SKILL • SERVICE</div>
  </div>
  <div class="id-card">
    <div class="header">WORKER <span>INFORMATION</span></div>
    <div class="back-content">
      <div>Primary Skill: <b>$skill</b></div>
      <div>Experience: <b>$exp</b></div>
      <div>Service Area: <b>$area</b></div>
      <div>Verification: <b>$status</b></div>
      <hr>
      <b>Important Information</b>
      <ul>
        <li>This card belongs to the registered ShramSetu worker.</li>
        <li>Only approved and active workers can accept bookings.</li>
        <li>Scan the QR code to verify current worker status.</li>
      </ul>
      <p>Issued by ShramSetu and $fed.</p>
    </div>
    <div class="footer">LOCAL SKILLED SERVICES</div>
  </div>
</div>
<script>
new QRCode(document.getElementById("qrcode"), {
  text: $verifyUrlJson,
  width: 105,
  height: 105,
  colorDark: "#0D3557",
  colorLight: "#FFFFFF",
  correctLevel: QRCode.CorrectLevel.H
});
</script>
</body>
</html>''';
  }
}
