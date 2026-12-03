import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/core/services/worker_id_card_export_service.dart';
import 'package:app/core/services/worker_photo_crop_service.dart';
import 'package:app/features/admin/data/repositories/mock_admin_repository.dart';
import 'package:app/features/admin/presentation/screens/admin_workers_screen.dart';
import 'package:app/features/worker/data/models/worker_models.dart';
import 'package:app/features/worker/presentation/widgets/worker_id_card_widget.dart';

WorkerProfile _sampleWorker() {
  return WorkerProfile(
    id: 'w-id-test-01',
    name: 'Rohit Shinde',
    profileImage: '',
    phone: '9876543210',
    skills: const ['Electrical Repair & Installation'],
    experience: '3 Years',
    rating: 4.9,
    completedJobs: 42,
    earnings: 18500,
    isVerified: true,
    verificationStatus: VerificationStatus.approved,
    isAvailable: true,
    serviceLocation: 'Pune, Pimpri-Chinchwad, Hinjewadi',
    serviceAreas: const ['Pune', 'Pimpri-Chinchwad', 'Hinjewadi'],
    guildName: 'Pune District Labour Cooperative Federation',
    guildId: 'SS-IN-PUN-000245',
    federationRefId: '11111111-0000-0000-0000-000000000001',
    district: 'Pune',
    city: 'Pune',
    state: 'Maharashtra',
    trade: 'Electrician',
    primarySkill: 'Electrical Repair & Installation',
    membershipId: 'SS-IN-PUN-000245',
    workerSerial: 245,
    workerCode: 'SS-IN-PUN-000245',
    countryCode: 'IN',
    verificationToken: 'SSV-ROHIT-PUN-000245',
    registeredAt: DateTime(2026, 3, 10),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    LocalStorageService.remove('active_user_id');
    DI.setup();
    MockAdminRepository().resetForTesting();
  });

  group('ShramSetu Worker ID Card, Formatting, QR & Download Tests', () {
    test('WorkerProfile formats structured IDs based on Federation, Country, and Serial', () {
      expect(
        WorkerProfile.formatStructuredWorkerCode(
          countryCode: 'IN',
          federationRefId: '11111111-0000-0000-0000-000000000001',
          serial: 1,
        ),
        equals('SS-IN-PUN-000001'),
      );
      expect(
        WorkerProfile.formatStructuredWorkerCode(
          countryCode: 'IN',
          federationRefId: '55555555-0000-0000-0000-000000000005',
          serial: 42,
        ),
        equals('SS-IN-NGP-000042'),
      );
      expect(
        WorkerProfile.formatStructuredWorkerCode(
          countryCode: 'IN',
          guildName: 'Nashik District Artisans Cooperative Union',
          serial: 7,
        ),
        equals('SS-IN-NSK-000007'),
      );

      final w = _sampleWorker();
      expect(w.formattedWorkerId, equals('SS-IN-PUN-000245'));
      expect(
        w.publicVerificationUrl,
        equals('https://deveshambekar.github.io/ShramSetu/#/verify/worker/SSV-ROHIT-PUN-000245'),
      );
    });

    test('WorkerIdCardExportService builds valid PDF & HTML card with DB fields and QR URL', () async {
      final w = _sampleWorker();

      final pdfBytes = await WorkerIdCardExportService.buildIdCardPdfBytes(
        w,
        fetchRemotePhoto: false,
      );
      expect(pdfBytes.length, greaterThan(1500));
      expect(utf8.decode(pdfBytes.sublist(0, 5)), equals('%PDF-'));

      final html = WorkerIdCardExportService.buildPrintableHtmlCard(w);
      expect(html, contains('Rohit Shinde'));
      expect(html, contains('SS-IN-PUN-000245'));
      expect(html, contains('Pune District Labour Cooperative Federation'));
      expect(html, contains('Electrical Repair &amp; Installation'));
      expect(html, contains('https://deveshambekar.github.io/ShramSetu/#/verify/worker/SSV-ROHIT-PUN-000245'));
    });

    testWidgets('ID Card modal displays Front/Back template fields, dynamic QR, Download button, and Live Verify', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final w = _sampleWorker();

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showWorkerIdCardModal(ctx, w),
                child: const Text('Open ID Card'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open ID Card'));
      await tester.pumpAndSettle();

      expect(find.text('Digital Worker Identity Card'), findsOneWidget);
      expect(find.text('Rohit Shinde'), findsOneWidget);
      expect(find.text('Verified Worker'), findsOneWidget);
      expect(find.text('Worker ID: SS-IN-PUN-000245'), findsOneWidget);
      expect(find.text('Pune District Labour Cooperative Federation'), findsOneWidget);
      expect(find.text('Member Since : Mar 2026'), findsOneWidget);
      expect(find.byType(ShramSetuQrCodeView), findsOneWidget);
      expect(find.text('Download ID Card (PDF)'), findsOneWidget);

      // Flip to Back Side
      await tester.tap(find.text('Back Side'));
      await tester.pumpAndSettle();

      expect(find.text('Worker Details'), findsOneWidget);
      expect(find.text('Electrical Repair & Installation'), findsOneWidget);
      expect(find.text('3 Years'), findsOneWidget);
      expect(find.text('Pune, Pimpri-Chinchwad, Hinjewadi'), findsOneWidget);
      expect(find.text('KYC, Skill & Federation Verified'), findsOneWidget);

      // Navigate to live QR verification view
      await tester.ensureVisible(find.text('Verify QR Live'));
      await tester.tap(find.text('Verify QR Live'));
      await tester.pumpAndSettle();

      expect(find.text('ShramSetu Live ID Verification'), findsOneWidget);
      expect(find.text('Verified Worker'), findsOneWidget);
      expect(find.text('ID: SS-IN-PUN-000245'), findsOneWidget);
    });

    testWidgets('AdminWorkersScreen exposes ID Card action for issuing/downloading any worker ID card', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(const MaterialApp(home: AdminWorkersScreen(isSuperAdmin: true)));
      await tester.pumpAndSettle();

      expect(find.text('ID Card'), findsAtLeastNWidgets(1));
      await tester.tap(find.text('ID Card').first);
      await tester.pumpAndSettle();

      expect(find.text('Digital Worker Identity Card'), findsOneWidget);
      expect(find.text('Download ID Card (PDF)'), findsOneWidget);
      expect(find.text('Copy HTML Card'), findsNothing);
    });

    test('PDF ID card uses exact PAN card dimensions (85.60mm x 53.98mm) on both sides', () async {
      final w = _sampleWorker();
      final pdfBytes = await WorkerIdCardExportService.buildIdCardPdfBytes(
        w,
        fetchRemotePhoto: false,
      );
      final pdfAscii = latin1.decode(pdfBytes, allowInvalid: true);

      // 85.60 mm = 242.64567 pt, 53.98 mm = 153.01417 pt
      expect(WorkerIdCardExportService.panCardWidthMm, equals(85.60));
      expect(WorkerIdCardExportService.panCardHeightMm, equals(53.98));
      expect(pdfAscii, contains('/MediaBox[0 0 242.64567 153.01417]'));
      expect('/MediaBox[0 0 242.64567 153.01417]'.allMatches(pdfAscii).length, equals(2));
    });

    test('WorkerPhotoCropService cuts landscape, square, and tall photos to identical 4:5 (480x600) ratio', () {
      for (final dims in const [(1200, 600), (800, 800), (400, 1000)]) {
        final rawImg = img.Image(width: dims.$1, height: dims.$2);
        img.fill(rawImg, color: img.ColorRgb8(13, 53, 87));
        final encoded = Uint8List.fromList(img.encodePng(rawImg));

        final croppedBytes = WorkerPhotoCropService.cropToIdCardRatio(encoded);
        final decoded = img.decodeImage(croppedBytes);

        expect(decoded, isNotNull);
        expect(decoded!.width, equals(WorkerPhotoCropService.targetWidth));
        expect(decoded.height, equals(WorkerPhotoCropService.targetHeight));
        expect(decoded.width / decoded.height, closeTo(0.80, 0.001));
      }
    });
  });
}
