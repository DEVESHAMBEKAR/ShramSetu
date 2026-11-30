import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/app_config.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/models/fairmatch_models.dart';
import 'package:app/core/services/live_location_tracking_service.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/core/services/shared_booking_store.dart';
import 'package:app/features/customer/presentation/screens/customer_live_tracking_screen.dart';
import 'package:app/features/worker/data/models/worker_models.dart';
import 'package:app/features/worker/data/repositories/supabase_worker_repository.dart';
import 'package:app/features/worker/presentation/screens/worker_job_detail_screen.dart';
import 'package:app/core/services/location_service.dart';
import 'package:app/shared/widgets/address_map_picker_tile.dart';
import 'package:app/shared/widgets/live_delivery_map_widget.dart';
import 'package:app/shared/widgets/map_location_picker_screen.dart';

void main() {
  setUp(() {
    LocalStorageService.clear();
    DI.setup();
    SharedBookingStore.instance.resetDemoData();
  });

  group('FairMatch & JobRequest Model Resilience', () {
    test('FairMatchResult.fromJson resolves category from requested_service_id and trade hints', () {
      final plumberMatch = FairMatchResult.fromJson({
        'id': 'w_99',
        'name': 'Ramesh Kulkarni',
        'requested_service_id': '22222222-2222-2222-2222-222222222222',
        'trade': 'Plumber',
        'score': 0.92,
      }, 1);
      expect(plumberMatch.worker.categoryId, equals('c2'));
      expect(plumberMatch.worker.name, equals('Ramesh Kulkarni'));

      final applianceMatch = FairMatchResult.fromJson(
        Map<String, dynamic>.from(<dynamic, dynamic>{
          'id': 'w_100',
          'name': 'Suresh Patil',
          'primary_skill': 'AC & Appliance Repair',
          'score': 0.88,
        }),
        2,
      );
      expect(applianceMatch.worker.categoryId, equals('c6'));
    });

    test('JobRequest preserves live worker and customer GPS trace coordinates in copyWith', () {
      final job = JobRequest(
        id: 'job_trace_1',
        customerId: 'cust_1',
        customerName: 'Asha Kulkarni',
        customerLocation: 'Kothrud Depot, Pune',
        customerPhone: '9876543210',
        serviceName: 'Pipe Leak Fix',
        date: 'Today',
        time: '02:00 PM',
        baseAmount: 450,
        laborAllowance: 50,
        status: BookingStatus.onTheWay,
        createdAt: '2026-11-29T10:00:00Z',
        otp: '8492',
        workerPhone: '9988776655',
        workerLocationTag: 'Karve Nagar, Pune',
        workerLat: 18.4910,
        workerLng: 73.8140,
        customerLat: 18.5074,
        customerLng: 73.8077,
      );

      final updated = job.copyWith(workerLat: 18.5020, workerLng: 73.8100);
      expect(updated.workerLat, closeTo(18.5020, 0.0001));
      expect(updated.workerLng, closeTo(73.8100, 0.0001));
      expect(updated.customerLat, closeTo(18.5074, 0.0001));
      expect(updated.customerLng, closeTo(73.8077, 0.0001));
      expect(updated.workerPhone, equals('9988776655'));
      expect(updated.workerLocationTag, equals('Karve Nagar, Pune'));
    });
  });

  group('Zepto-style Live Delivery & Fleet Map Widgets', () {
    test('AppConfig.cartoVoyagerTileUrl appends key when configured and falls back to OSM when empty', () {
      addTearDown(dotenv.clean);
      dotenv.clean();
      expect(
        AppConfig.cartoVoyagerTileUrl(14, 11548, 7280),
        equals('https://tile.openstreetmap.org/14/11548/7280.png'),
      );

      dotenv.loadFromString(envString: 'CARTO_API_KEY=sample_carto_key_123');
      expect(
        AppConfig.cartoVoyagerTileUrl(14, 11548, 7280),
        equals('https://a.basemaps.cartocdn.com/rastertiles/voyager/14/11548/7280.png?key=sample_carto_key_123'),
      );
    });

    testWidgets('LiveDeliveryMapWidget renders live rider corridor, distance, and ETA', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 360,
              width: 420,
              child: LiveDeliveryMapWidget(
                workerLat: 18.4910,
                workerLng: 73.8140,
                customerLat: 18.5074,
                customerLng: 73.8077,
                workerName: 'Ramesh',
                customerLabel: 'Kothrud, Pune',
                status: BookingStatus.onTheWay,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.textContaining('km'), findsWidgets);
      expect(find.textContaining('min'), findsWidgets);
      expect(find.textContaining('Ramesh'), findsWidgets);
    });

    testWidgets('LiveDeliveryMapWidget centers worker and home pins regardless of label width and animates live point updates', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                height: 300,
                width: 400,
                child: LiveDeliveryMapWidget(
                  workerLat: 18.4575,
                  workerLng: 73.8677,
                  customerLat: 18.4682,
                  customerLng: 73.8368,
                  workerName: 'Devesh',
                  customerLabel: 'Your Home',
                  status: BookingStatus.onTheWay,
                  isLiveGps: true,
                  enableRoadRouting: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('LIVE GPS'), findsOneWidget);

      final initialHomeCenter = tester.getCenter(find.byIcon(Icons.home));
      final initialWorkerCenter = tester.getCenter(find.byIcon(Icons.two_wheeler));
      expect((initialHomeCenter - initialWorkerCenter).distance, greaterThan(40));

      // Push a new real-time point-to-point coordinate closer to customer
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                height: 300,
                width: 400,
                child: LiveDeliveryMapWidget(
                  workerLat: 18.4640,
                  workerLng: 73.8450,
                  customerLat: 18.4682,
                  customerLng: 73.8368,
                  workerName: 'Devesh',
                  customerLabel: 'Your Home',
                  status: BookingStatus.onTheWay,
                  isLiveGps: true,
                  enableRoadRouting: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 750));

      final movedHomeCenter = tester.getCenter(find.byIcon(Icons.home));
      final movedWorkerCenter = tester.getCenter(find.byIcon(Icons.two_wheeler));
      expect(movedWorkerCenter.dx, isNot(equals(initialWorkerCenter.dx)));
      expect(movedHomeCenter.dx, isNot(equals(movedWorkerCenter.dx)));
    });

    test('LiveLocationTrackingService streams point-to-point worker GPS positions live', () async {
      final received = <LiveWorkerPosition>[];
      final sub = LiveLocationTrackingService.instance
          .watchWorkerLocation('w_live_test')
          .listen(received.add);

      final t0 = DateTime.now().toUtc();
      await LiveLocationTrackingService.instance.publishPosition(
        LiveWorkerPosition(
          workerId: 'w_live_test',
          bookingId: 'bk_live_1',
          latitude: 18.4580,
          longitude: 73.8660,
          updatedAt: t0,
        ),
        persistToDb: false,
      );
      await LiveLocationTrackingService.instance.publishPosition(
        LiveWorkerPosition(
          workerId: 'w_live_test',
          bookingId: 'bk_live_1',
          latitude: 18.4620,
          longitude: 73.8510,
          updatedAt: t0.add(const Duration(seconds: 2)),
        ),
        persistToDb: false,
      );

      await Future<void>.delayed(const Duration(milliseconds: 20));
      await sub.cancel();

      expect(received.length, greaterThanOrEqualTo(2));
      expect(received.last.latitude, closeTo(18.4620, 0.0001));
      expect(received.last.longitude, closeTo(73.8510, 0.0001));
    });

    testWidgets('LiveFleetMapWidget displays workers and handles delivery marker selection', (tester) async {
      FleetDeliveryMarker? selected;
      const marker = FleetDeliveryMarker(
        bookingId: 'bk_fleet_1',
        workerName: 'Ramesh',
        customerName: 'Asha',
        serviceName: 'Plumbing',
        status: BookingStatus.onTheWay,
        workerLat: 18.4910,
        workerLng: 73.8140,
        customerLat: 18.5074,
        customerLng: 73.8077,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 360,
              width: 500,
              child: LiveFleetMapWidget(
                workers: const [
                  FleetWorkerMarker(
                    workerId: 'w1',
                    name: 'Ramesh',
                    trade: 'Plumber',
                    latitude: 18.4910,
                    longitude: 73.8140,
                    isAvailable: true,
                  ),
                ],
                deliveries: const [marker],
                onDeliveryTap: (d) => selected = d,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.textContaining('1 Workers'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.two_wheeler).first);
      await tester.pump();
      expect(selected?.bookingId, equals('bk_fleet_1'));
    });
  });

  group('Valid OTP & Hiding Empty OTP Blocks', () {
    testWidgets('CustomerLiveTrackingScreen renders valid fallback OTP digits and hides OTP blocks after validation', (tester) async {
      final bookingId = await tester.runAsync(() => DI.customerRepo.createBooking(
        workerId: 'w1',
        serviceId: 'c2',
        scheduledDate: 'Today',
        scheduledTime: '03:00 PM',
        amount: 499,
        addressId: 'addr_1',
      ));
      expect(bookingId, isNotNull);

      final bookingDetails = SharedBookingStore.instance.getBookingDetails(bookingId!);
      final rawOtp = bookingDetails?['otp']?.toString().trim() ?? '';
      final expectedOtp = rawOtp.length == 4 ? rawOtp : '8492';

      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: CustomerLiveTrackingScreen(bookingId: bookingId),
        ),
      );
      // Use bounded pumps because LiveDeliveryMapWidget has an infinite radar pulse animation
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Valid fallback completion PIN ('8492') is rendered when DB otp is absent or 4-digit
      expect(find.text('STEP 2: COMPLETION PIN'), findsOneWidget);
      expect(find.text('Validate OTP'), findsOneWidget);

      // Open completion OTP validation dialog via Step 2 Validate OTP button
      await tester.ensureVisible(find.text('Validate OTP'));
      await tester.tap(find.text('Validate OTP'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Validate Completion OTP'), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, expectedOtp);
      await tester.tap(find.text('Validate OTP').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // OTP blocks disappear once validated
      expect(find.text('STEP 1: START PIN'), findsNothing);
      expect(find.text('STEP 2: COMPLETION PIN'), findsNothing);
      expect(find.textContaining('OTP Validated'), findsWidgets);
    });

    testWidgets('CustomerLiveTrackingScreen hides Switch & Pay button once payment completes', (tester) async {
      final bookingId = await tester.runAsync(() => DI.customerRepo.createBooking(
        workerId: 'w1',
        serviceId: 'c2',
        scheduledDate: 'Today',
        scheduledTime: '03:00 PM',
        amount: 393,
        addressId: 'addr_1',
        paymentMethod: 'CASH',
      ));
      expect(bookingId, isNotNull);

      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: CustomerLiveTrackingScreen(bookingId: bookingId!),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Switch & Pay via Razorpay / Online UPI'), findsOneWidget);
      expect(find.text('Cash on Service'), findsOneWidget);

      await tester.runAsync(() => SharedBookingStore.instance.updatePaymentMethod(bookingId, 'RAZORPAY'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Switch & Pay via Razorpay / Online UPI'), findsNothing);
      expect(find.text('Safe Escrow Deposit'), findsOneWidget);
      expect(find.text('Total Amount Locked'), findsOneWidget);
    });

    testWidgets('WorkerJobDetailScreen hides 4-box empty OTP grid after validating completion OTP', (tester) async {
      final jobs = await tester.runAsync(() => DI.workerRepo.getWorkerBookings()) ?? [];
      expect(jobs.isNotEmpty, isTrue);
      final targetJob = jobs.firstWhere(
        (j) => j.status != BookingStatus.completed,
        orElse: () => jobs.first,
      );
      final rawOtp = targetJob.otp?.trim() ?? '';
      final expectedOtp = rawOtp.length == 4 ? rawOtp : '8492';

      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: WorkerJobDetailScreen(jobId: targetJob.id),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      final otpFields = find.byType(TextField);
      expect(otpFields, findsNWidgets(4));
      expect(find.text('Validate Customer OTP'), findsOneWidget);

      // Enter first 3 digits, then validate explicitly (or type 4th digit to auto-validate)
      for (int i = 0; i < 4; i++) {
        await tester.enterText(otpFields.at(i), expectedOtp[i]);
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // 4-box empty OTP grid & submit button disappear completely once OTP is validated
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Validate Customer OTP'), findsNothing);
      expect(find.textContaining('OTP Verified!'), findsOneWidget);
    });
  });

  group('Address Map Picker Tile & Geo Resolution', () {
    testWidgets('AddressMapPickerTile toggles between unpinned and pinned GPS states without overflow', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AddressMapPickerTile(onLocationPicked: (_) {}),
                    const SizedBox(height: 12),
                    AddressMapPickerTile(
                      latitude: 18.4631,
                      longitude: 73.8224,
                      onLocationPicked: (_) {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Pick Location on Map'), findsOneWidget);
      expect(find.text('Open Map'), findsOneWidget);
      expect(find.text('Location Pinned on Map'), findsOneWidget);
      expect(find.text('Change Pin'), findsOneWidget);
      expect(find.textContaining('18.4631, 73.8224'), findsOneWidget);

      await tester.tap(find.text('Open Map'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(MapLocationPickerScreen), findsOneWidget);
    });

    test('ResolvedGeoFormFields normalizes state, district, and area from GeoAddress', () {
      final resolved = ResolvedGeoFormFields.resolve(
        geo: const GeoAddress(
          addressLine: 'Sinhagad Road',
          area: 'Vadgaon Budruk',
          city: 'Pune',
          state: 'Maharashtra',
          postalCode: '411041',
        ),
        fallbackState: 'Maharashtra',
        fallbackDistrict: 'Pune',
        fallbackArea: 'Kothrud',
      );
      expect(resolved.state, equals('Maharashtra'));
      expect(resolved.district, equals('Pune'));
      expect(resolved.area, equals('Vadgaon Budruk'));
      expect(resolved.areas.contains('Vadgaon Budruk'), isTrue);
    });

    test('ResolvedGeoFormFields.resolveWithPincode resolves Pune instead of alphabetical Ahmednagar for Narhe/411041 pin', () async {
      final resolved = await ResolvedGeoFormFields.resolveWithPincode(
        geo: const GeoAddress(
          addressLine: 'Narhe Gaon Road',
          area: 'Dhayari',
          city: 'Narhe',
          district: 'Pune',
          state: 'Maharashtra',
          postalCode: '411041',
        ),
        fallbackState: 'Maharashtra',
        fallbackDistrict: 'Pune',
        fallbackArea: 'Kothrud',
      );
      expect(resolved.state, equals('Maharashtra'));
      expect(resolved.district, equals('Pune'));
      expect(resolved.area, equals('Dhayari'));
      expect(resolved.areas.contains('Dhayari'), isTrue);

      // Even if reverse geocode omits district and sets suburb/village as city, PIN 411041 resolves District = Pune
      final resolvedViaPinOnly = await ResolvedGeoFormFields.resolveWithPincode(
        geo: const GeoAddress(
          addressLine: 'Narhe Gaon Road',
          area: 'Dhayari',
          city: 'Narhe',
          state: 'Maharashtra',
          postalCode: '411041',
        ),
        fallbackState: 'Maharashtra',
        fallbackDistrict: 'Ahmednagar',
        fallbackArea: 'Savedi',
      );
      expect(resolvedViaPinOnly.district, equals('Pune'));
      expect(resolvedViaPinOnly.area, equals('Dhayari'));

      // Even without a PIN code, talukas like Haveli Subdistrict resolve cleanly to Pune (not Ahmednagar)
      final resolvedNoPin = ResolvedGeoFormFields.resolve(
        geo: const GeoAddress(
          addressLine: 'Dhayari Road',
          area: 'Dhayari',
          city: 'Dhayari',
          district: 'Haveli Subdistrict',
          state: 'Maharashtra',
          postalCode: '',
        ),
        fallbackState: 'Maharashtra',
        fallbackDistrict: 'Pune',
        fallbackArea: 'Kothrud',
      );
      expect(resolvedNoPin.district, equals('Pune'));
      expect(resolvedNoPin.area, equals('Dhayari'));
    });

    test('SharedBookingStore.addExternalBooking with notify: false prevents onChange feedback loops', () async {
      int events = 0;
      final sub = SharedBookingStore.instance.onChange.listen((_) => events++);
      addTearDown(sub.cancel);

      SharedBookingStore.instance.addExternalBooking({
        'id': 'ext_silent_1',
        'status': 'accepted',
      }, notify: false);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(events, equals(0));
      expect(SharedBookingStore.instance.getBookingById('ext_silent_1')?['status'], equals('accepted'));
    });

    test('SupabaseWorkerRepository.matchSessionWorkerIds finds bookings across split UUIDs for same artisan', () {
      const seededDeveshId = '19b8e615-d600-4945-8ecf-173a6e6d079e';
      const signupDeveshId = 'aaaaaaaa-1111-2222-3333-bbbbbbbbbbbb';
      const otherArtisanId = '99999999-1111-2222-3333-444444444444';

      final matched = SupabaseWorkerRepository.matchSessionWorkerIds(
        candidateRows: [
          {
            'id': seededDeveshId,
            'users': {'full_name': 'Devesh', 'phone': '+91 86682 66766', 'email': ''},
          },
          {
            'id': signupDeveshId,
            'users': {'full_name': 'Devesh', 'phone': '8668266766', 'email': 'devesh@example.com'},
          },
          {
            'id': otherArtisanId,
            'users': {'full_name': 'Rahul Patil', 'phone': '9876543210', 'email': 'rahul@example.com'},
          },
        ],
        authUserId: seededDeveshId,
        sessionPhone: '8668266766',
        sessionName: 'Devesh',
      );

      expect(matched.contains(seededDeveshId), isTrue);
      expect(matched.contains(signupDeveshId), isTrue);
      expect(matched.contains(otherArtisanId), isFalse);
    });
  });

  group('Accept-Order Origin & Start-Travel Live Tracing', () {
    test('LiveWorkerPosition round-trips origin_latitude and origin_longitude', () {
      final pos = LiveWorkerPosition(
        workerId: 'w_origin_1',
        bookingId: 'b_origin_1',
        latitude: 18.4620,
        longitude: 73.8310,
        originLatitude: 18.4510,
        originLongitude: 73.8215,
        updatedAt: DateTime.utc(2026, 11, 29, 15, 30),
      );

      final parsed = LiveWorkerPosition.fromJson(pos.toJson());
      expect(parsed, isNotNull);
      expect(parsed!.originLatitude, closeTo(18.4510, 0.0001));
      expect(parsed.originLongitude, closeTo(73.8215, 0.0001));
      expect(parsed.latitude, closeTo(18.4620, 0.0001));
      expect(parsed.longitude, closeTo(73.8310, 0.0001));
    });

    test('startWorkerTracking starts live trace from accepted order coordinates and preserves trip origin', () async {
      const bookingId = 'b_accept_origin_99';
      const workerId = 'w_accept_origin_99';
      LiveLocationTrackingService.instance.setAcceptOrigin(
        bookingId: bookingId,
        latitude: 18.4495,
        longitude: 73.8280,
      );

      final emitted = <LiveWorkerPosition>[];
      final sub = LiveLocationTrackingService.instance.watchWorkerLocation(workerId).listen(emitted.add);
      addTearDown(() async {
        await sub.cancel();
        await LiveLocationTrackingService.instance.stopWorkerTracking();
      });

      await LiveLocationTrackingService.instance.startWorkerTracking(
        workerId: workerId,
        bookingId: bookingId,
        persistToDb: false,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(emitted, isNotEmpty);
      expect(emitted.first.latitude, closeTo(18.4495, 0.0001));
      expect(emitted.first.longitude, closeTo(73.8280, 0.0001));
      expect(emitted.first.originLatitude, closeTo(18.4495, 0.0001));
      expect(emitted.first.originLongitude, closeTo(73.8280, 0.0001));

      // Simulate worker moving forward after starting travel
      await LiveLocationTrackingService.instance.publishPosition(
        LiveWorkerPosition(
          workerId: workerId,
          bookingId: bookingId,
          latitude: 18.4560,
          longitude: 73.8325,
          originLatitude: 18.4495,
          originLongitude: 73.8280,
          updatedAt: DateTime.now().toUtc(),
        ),
        persistToDb: false,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final latest = LiveLocationTrackingService.instance.getLatestPosition(workerId);
      expect(latest?.latitude, closeTo(18.4560, 0.0001));
      expect(latest?.originLatitude, closeTo(18.4495, 0.0001));
    });

    testWidgets('CustomerLiveTrackingScreen pins accept location before travel and traces from accept origin once en route', (tester) async {
      const bookingId = 'booking_accept_to_travel_test';
      const workerId = 'worker_accept_to_travel_test';
      SharedBookingStore.instance.addExternalBooking({
        'id': bookingId,
        'worker_id': workerId,
        'worker_name': 'Atharva',
        'status': 'accepted',
        'base_amount': 350,
        'labor_allowance': 35,
        'workers': {
          'id': workerId,
          'latitude': 18.4512,
          'longitude': 73.8222,
          'users': {'full_name': 'Atharva', 'phone': '8625032942'},
        },
        'addresses': {
          'address_line': 'Narhe Road',
          'area': 'Vadgaon Budruk',
          'city': 'Pune',
          'latitude': 18.4682,
          'longitude': 73.8368,
        },
      }, notify: false);

      await tester.pumpWidget(
        const MaterialApp(
          home: CustomerLiveTrackingScreen(bookingId: bookingId),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      var map = tester.widget<LiveDeliveryMapWidget>(find.byType(LiveDeliveryMapWidget));
      expect(map.originLat, closeTo(18.4512, 0.0001));
      expect(map.originLng, closeTo(73.8222, 0.0001));
      expect(map.workerLat, closeTo(18.4512, 0.0001));
      expect(map.isLiveGps, isFalse);

      // Worker clicks Start Journey -> status becomes on_the_way and emits moved GPS with accept origin
      SharedBookingStore.instance.addExternalBooking({
        'id': bookingId,
        'worker_id': workerId,
        'worker_name': 'Atharva',
        'status': 'on_the_way',
        'base_amount': 350,
        'labor_allowance': 35,
        'workers': {
          'id': workerId,
          'latitude': 18.4512,
          'longitude': 73.8222,
          'users': {'full_name': 'Atharva', 'phone': '8625032942'},
        },
        'addresses': {
          'address_line': 'Narhe Road',
          'area': 'Vadgaon Budruk',
          'city': 'Pune',
          'latitude': 18.4682,
          'longitude': 73.8368,
        },
      });
      await LiveLocationTrackingService.instance.publishPosition(
        LiveWorkerPosition(
          workerId: workerId,
          bookingId: bookingId,
          latitude: 18.4590,
          longitude: 73.8295,
          originLatitude: 18.4512,
          originLongitude: 73.8222,
          updatedAt: DateTime.now().toUtc(),
        ),
        persistToDb: false,
      );
      await tester.pump(const Duration(milliseconds: 500));

      map = tester.widget<LiveDeliveryMapWidget>(find.byType(LiveDeliveryMapWidget));
      expect(map.isLiveGps, isTrue);
      expect(map.originLat, closeTo(18.4512, 0.0001));
      expect(map.originLng, closeTo(73.8222, 0.0001));
      expect(map.workerLat, closeTo(18.4590, 0.0001));
      expect(map.workerLng, closeTo(73.8295, 0.0001));
      expect(find.textContaining('Paud Phata bypass'), findsNothing);
      expect(find.textContaining('Inspection & tap leakage repair'), findsNothing);
    });

    testWidgets('WorkerJobDetailScreen renders live route map after start travel and real-time service timeline without dummy strings', (tester) async {
      const bookingId = 'worker_live_map_timeline_test';
      const workerId = 'worker_atharva_test';
      LiveLocationTrackingService.instance.setAcceptOrigin(
        bookingId: bookingId,
        latitude: 18.4501,
        longitude: 73.8205,
      );
      LiveLocationTrackingService.instance.recordStatusTimestamp(
        bookingId,
        BookingStatus.accepted,
        at: DateTime(2026, 11, 29, 14, 15),
      );
      LiveLocationTrackingService.instance.recordStatusTimestamp(
        bookingId,
        BookingStatus.onTheWay,
        at: DateTime(2026, 11, 29, 14, 22),
      );

      SharedBookingStore.instance.addExternalBooking({
        'id': bookingId,
        'worker_id': workerId,
        'worker_name': 'Atharva',
        'customer_name': 'Suryakant',
        'customer_location': 'Sinhagad Road, Dhayari',
        'service_name': 'Electrical Wiring Check',
        'status': 'on_the_way',
        'base_amount': 400,
        'labor_allowance': 40,
        'customer_lat': 18.4682,
        'customer_lng': 73.8368,
        'workers': {
          'id': workerId,
          'latitude': 18.4501,
          'longitude': 73.8205,
          'users': {'full_name': 'Atharva', 'phone': '8625032942'},
        },
      }, notify: false);

      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: WorkerJobDetailScreen(jobId: bookingId),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('LIVE ROUTE TO CUSTOMER'), findsOneWidget);
      final map = tester.widget<LiveDeliveryMapWidget>(find.byType(LiveDeliveryMapWidget));
      expect(map.originLat, closeTo(18.4501, 0.0001));
      expect(map.originLng, closeTo(73.8205, 0.0001));
      expect(map.status, equals(BookingStatus.onTheWay));

      // Verify real-time timeline updates & absence of all hardcoded dummy strings
      expect(find.textContaining('Kothrud Stand'), findsNothing);
      expect(find.textContaining('Sai Shraddha Apts'), findsNothing);
      expect(find.textContaining('Tap spindle dismantle'), findsNothing);
      expect(find.textContaining('Rahul Patil'), findsNothing);
      expect(find.text('2:15 PM'), findsOneWidget);
      expect(find.text('2:22 PM'), findsOneWidget);
      expect(find.textContaining('Sinhagad Road, Dhayari'), findsWidgets);
    });

    testWidgets('CustomerLiveTrackingScreen Service Milestones update immediately when worker broadcasts start travel', (tester) async {
      const bookingId = 'booking_realtime_milestone_push';
      const workerId = 'worker_sahil_push';
      SharedBookingStore.instance.addExternalBooking({
        'id': bookingId,
        'worker_id': workerId,
        'worker_name': 'sahil',
        'status': 'pending',
        'base_amount': 358,
        'labor_allowance': 35,
        'workers': {
          'id': workerId,
          'users': {'full_name': 'sahil', 'phone': '9876500001'},
        },
        'addresses': {
          'address_line': 'Narhe Gaon Road',
          'area': 'Sinhagad Road',
          'city': 'Pune',
          'latitude': 18.4682,
          'longitude': 73.8368,
        },
      }, notify: false);

      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: CustomerLiveTrackingScreen(bookingId: bookingId),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.textContaining('Waiting for sahil to start journey'), findsOneWidget);

      // Worker starts travel and pushes status broadcast -> customer milestone flips immediately
      await LiveLocationTrackingService.instance.publishBookingStatus(
        bookingId: bookingId,
        status: BookingStatus.onTheWay,
        workerId: workerId,
        timestamp: DateTime(2026, 11, 29, 22, 5),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.textContaining('Waiting for sahil to start journey'), findsNothing);
      expect(find.textContaining('Live GPS from'), findsOneWidget);
      expect(find.text('10:05 PM'), findsOneWidget);
    });
  });

  group('Worker OTP Validation & Cash Completion Flow', () {
    testWidgets('WorkerJobDetailScreen validates pasted 4-digit OTP and completes Cash on Service job via confirmation modal', (tester) async {
      const bookingId = 'booking_worker_otp_cash_test';
      const workerId = 'worker_abdus_test';
      SharedBookingStore.instance.addExternalBooking({
        'id': bookingId,
        'worker_id': workerId,
        'worker_name': 'Abdus',
        'customer_id': 'cust_otp_test',
        'customer_name': 'Suryakant',
        'customer_location': 'Narhe Gaon Road, Dhayari',
        'customer_phone': '+91 98222 11100',
        'service_name': 'General Service',
        'status': 'inProgress',
        'base_amount': 358,
        'labor_allowance': 35,
        'payment_method': 'CASH',
        'otp': '9776',
      }, notify: false);

      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: WorkerJobDetailScreen(jobId: bookingId),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      final otpFields = find.byType(TextField);
      expect(otpFields, findsNWidgets(4));

      // First enter wrong OTP -> shows error without wiping fields
      await tester.enterText(otpFields.at(0), '1234');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.textContaining('Invalid OTP (1234)'), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(4));

      // Now paste the actual 4-digit OTP '9776' into box 0 -> auto-distributes & validates
      await tester.enterText(otpFields.at(0), '9776');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(TextField), findsNothing);
      expect(find.textContaining('OTP Verified! Handover receipt & collect ₹393 cash.'), findsOneWidget);

      // Tap Complete Work -> opens Confirm Cash Received modal -> Confirm Cash & Complete
      final completeBtn = find.text('Complete Work (Req. Customer OTP)');
      await tester.ensureVisible(completeBtn);
      await tester.tap(completeBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Confirm Cash Received'), findsOneWidget);
      await tester.tap(find.text('Confirm Cash & Complete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      final updated = SharedBookingStore.instance.getBookingById(bookingId);
      expect(updated?['status'], BookingStatus.completed.toDbString());
    });

    test('MockWorkerRepository verifyCompletionOtp validates stored booking OTP accurately', () async {
      const bookingId = 'repo_otp_verify_1';
      SharedBookingStore.instance.addExternalBooking({
        'id': bookingId,
        'worker_id': 'w1',
        'status': 'inProgress',
        'otp': '9776',
      }, notify: false);

      expect(await DI.workerRepo.verifyCompletionOtp(bookingId, '9776'), isTrue);
      expect(await DI.workerRepo.verifyCompletionOtp(bookingId, '97-76'), isTrue);
      expect(await DI.workerRepo.verifyCompletionOtp(bookingId, '8492'), isFalse);
      expect(await DI.workerRepo.verifyCompletionOtp(bookingId, '123'), isFalse);
    });
  });
}
