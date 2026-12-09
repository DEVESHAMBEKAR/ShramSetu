import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/models/booking_status.dart';
import 'package:app/core/models/communication_models.dart';
import 'package:app/core/models/voice_call_models.dart';
import 'package:app/core/services/communication_service.dart';
import 'package:app/core/services/in_app_voice_call_service.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/core/services/notification_service.dart';
import 'package:app/core/services/shared_booking_store.dart';
import 'package:app/core/services/voice_call_ringtone_service.dart';
import 'package:app/core/services/voice_call_transport.dart';
import 'package:app/features/customer/presentation/screens/customer_booking_detail_screen.dart';
import 'package:app/shared/widgets/booking_communication_sheet.dart';
import 'package:app/shared/widgets/in_app_voice_call_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    LocalStorageService.clear();
    DI.setup();
    SharedBookingStore.instance.resetDemoData();
    InAppVoiceCallService.instance.resetForTesting();
  });

  tearDown(() {
    InAppVoiceCallService.instance.resetForTesting();
  });

  group('Connected-Worker-Only In-App Data Voice Call Policy', () {
    test('permits call only for assigned connected worker states and blocks pending/completed/unassigned', () {
      for (final allowedStatus in [
        BookingStatus.accepted,
        BookingStatus.onTheWay,
        BookingStatus.arrived,
        BookingStatus.inProgress,
      ]) {
        final ok = BookingCallEligibility.check(
          bookingId: 'b-active-1',
          bookingStatus: allowedStatus,
          assignedWorkerId: 'worker-1',
          callerRole: CommunicationRole.customer,
          calleeRole: CommunicationRole.worker,
          callerId: 'cust-1',
          calleeId: 'worker-1',
        );
        expect(ok.allowed, isTrue, reason: '$allowedStatus should allow connected call');
      }

      for (final blockedStatus in [
        BookingStatus.pending,
        BookingStatus.completed,
        BookingStatus.rejected,
        BookingStatus.cancelled,
      ]) {
        final denied = BookingCallEligibility.check(
          bookingId: 'b-blocked-1',
          bookingStatus: blockedStatus,
          assignedWorkerId: 'worker-1',
          callerRole: CommunicationRole.customer,
          calleeRole: CommunicationRole.worker,
          callerId: 'cust-1',
          calleeId: 'worker-1',
        );
        expect(denied.allowed, isFalse, reason: '$blockedStatus must block data call');
      }

      expect(
        BookingCallEligibility.check(
          bookingId: 'b-unassigned',
          bookingStatus: BookingStatus.accepted,
          assignedWorkerId: '',
          callerRole: CommunicationRole.customer,
          calleeRole: CommunicationRole.worker,
        ).allowed,
        isFalse,
      );

      expect(
        BookingCallEligibility.check(
          bookingId: '',
          bookingStatus: BookingStatus.accepted,
          assignedWorkerId: 'worker-1',
          callerRole: CommunicationRole.customer,
          calleeRole: CommunicationRole.worker,
        ).allowed,
        isFalse,
      );
    });

    testWidgets('blocks pending booking call in UI and prevents InAppVoiceCallScreen launch', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  InAppVoiceCallService.instance.startConnectedCall(
                    context,
                    bookingId: 'b-pending-only',
                    bookingStatus: BookingStatus.pending,
                    callerId: 'cust-1',
                    callerName: 'Aarav',
                    callerRole: CommunicationRole.customer,
                    calleeId: 'worker-1',
                    calleeName: 'Devesh',
                    calleeRole: CommunicationRole.worker,
                    assignedWorkerId: 'worker-1',
                  );
                },
                child: const Text('Attempt Call'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Attempt Call'));
      await tester.pumpAndSettle();

      expect(find.byType(InAppVoiceCallScreen), findsNothing);
      expect(find.textContaining('unlocks once your connected worker accepts'), findsOneWidget);
    });
  });

  group('WhatsApp-Style Data Call Flow & Controls', () {
    testWidgets('Customer initiates outgoing data call, toggles Mute/Speaker, ends call, and writes CALL_LOG', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final mockTransport = MockVoiceCallTransport();
      InAppVoiceCallService.instance.setTransportFactoryForTesting(() => mockTransport);

      await tester.pumpWidget(
        MaterialApp(
          home: CustomerBookingDetailScreen(
            booking: const {
              'id': 'b0799988-b38b-4e58-9358-3dc2f6dddfae',
              'status': 'onTheWay',
              'customer_id': 'cust-live-1',
              'customer_name': 'Suryakant',
              'worker_id': 'w-devesh-1',
              'worker_name': 'Devesh',
              'service_name': 'Tap & Pipe Repair',
              'base_amount': 393.0,
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Voice Call (Data)'));
      await tester.tap(find.text('Voice Call (Data)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(InAppVoiceCallScreen), findsOneWidget);
      expect(find.text('SHRAMSETU DATA VOICE CALL'), findsOneWidget);
      expect(
        find.descendant(of: find.byType(InAppVoiceCallScreen), matching: find.text('Devesh')),
        findsOneWidget,
      );
      expect(find.text('Using Internet Data • No SIM Cost'), findsOneWidget);

      await tester.tap(find.text('Mute'));
      await tester.pump();
      expect(mockTransport.isMuted, isTrue);
      expect(find.text('Unmute'), findsOneWidget);

      await tester.tap(find.text('Speaker'));
      await tester.pump();
      expect(mockTransport.isSpeakerOn, isTrue);
      expect(find.text('Speaker On'), findsOneWidget);

      await tester.tap(find.text('End Call'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1350));
      await tester.pumpAndSettle();

      final logs = await CommunicationService.instance.loadBookingThread(
        'b0799988-b38b-4e58-9358-3dc2f6dddfae',
      );
      expect(logs.any((m) => m.messageType == CommunicationMessageType.callLog), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Connected worker receives incoming WhatsApp-style call, accepts audio, and ends call cleanly', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final mockTransport = MockVoiceCallTransport();
      InAppVoiceCallService.instance.setTransportFactoryForTesting(() => mockTransport);

      SharedBookingStore.instance.addExternalBooking({
        'id': 'b-incoming-connected-1',
        'status': 'arrived',
        'customer_id': 'cust-99',
        'customer_name': 'Priya Kulkarni',
        'worker_id': 'w-99',
        'worker_name': 'Devesh',
        'service_name': 'Switchboard Replacement',
      });

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: NotificationService.navigatorKey,
          home: const Scaffold(body: Center(child: Text('Worker Portal Ready'))),
        ),
      );
      await tester.pumpAndSettle();

      await InAppVoiceCallService.instance.simulateIncomingCallForTesting(
        {
          'id': 'call-uuid-999',
          'booking_id': 'b-incoming-connected-1',
          'caller_id': 'cust-99',
          'caller_name': 'Priya Kulkarni',
          'caller_role': 'CUSTOMER',
          'callee_id': 'w-99',
          'callee_name': 'Devesh',
          'callee_role': 'WORKER',
          'service_name': 'Switchboard Replacement',
          'status': 'ringing',
          'sdp_offer': {'type': 'offer', 'sdp': 'mock-offer-sdp'},
          'started_at': DateTime.now().toIso8601String(),
        },
        currentUserRole: CommunicationRole.worker,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(InAppVoiceCallScreen), findsOneWidget);
      expect(find.text('Incoming ShramSetu Data Call...'), findsOneWidget);
      expect(find.text('Accept'), findsOneWidget);
      expect(find.text('Decline'), findsOneWidget);

      await tester.tap(find.text('Accept'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('HD Data Audio'), findsOneWidget);

      await tester.tap(find.text('End Call'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1350));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('BookingCommunicationSheet.showCallDialog disables Data Call when booking is completed', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  BookingCommunicationSheet.showCallDialog(
                    context,
                    bookingId: 'b-done-1',
                    bookingStatus: BookingStatus.completed,
                    currentUserRole: CommunicationRole.customer,
                    currentUserName: 'Priya',
                    currentUserId: 'c1',
                    counterpartName: 'Devesh',
                    counterpartRole: CommunicationRole.worker,
                    counterpartId: 'w1',
                    phoneNumber: '+91 86682 66766',
                  );
                },
                child: const Text('Open Call Options'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Call Options'));
      await tester.pumpAndSettle();

      expect(find.text('Data Call Only With Connected Worker'), findsOneWidget);
      expect(find.text('Copy & Dial'), findsOneWidget);
    });

    testWidgets('Ringtone/ringback starts during ringing and stops on accept, decline, or endCall', (tester) async {
      final mockTransport = MockVoiceCallTransport();
      InAppVoiceCallService.instance.setTransportFactoryForTesting(() => mockTransport);

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: NotificationService.navigatorKey,
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  InAppVoiceCallService.instance.startConnectedCall(
                    context,
                    bookingId: 'b-ringback-1',
                    bookingStatus: BookingStatus.accepted,
                    callerId: 'cust-ring-1',
                    callerName: 'Aarav',
                    callerRole: CommunicationRole.customer,
                    calleeId: 'worker-ring-1',
                    calleeName: 'Devesh',
                    calleeRole: CommunicationRole.worker,
                    assignedWorkerId: 'worker-ring-1',
                    pushCallScreen: false,
                  );
                },
                child: const Text('Start Outgoing Ring'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Start Outgoing Ring'));
      await tester.pump();
      expect(VoiceCallRingtoneService.instance.isPlaying, isTrue);

      await InAppVoiceCallService.instance.endCall(reason: 'Cancelled by caller');
      await tester.pump();
      expect(VoiceCallRingtoneService.instance.isPlaying, isFalse);

      // Now test incoming ringtone -> decline
      SharedBookingStore.instance.addExternalBooking({
        'id': 'b-ring-incoming-1',
        'status': 'onTheWay',
        'customer_id': 'cust-ring-2',
        'customer_name': 'Suryakant',
        'worker_id': 'w-ring-2',
        'worker_name': 'Devesh',
        'service_name': 'Fan Repair',
      });

      await InAppVoiceCallService.instance.simulateIncomingCallForTesting(
        {
          'id': 'call-ring-incoming-1',
          'booking_id': 'b-ring-incoming-1',
          'caller_id': 'cust-ring-2',
          'caller_name': 'Suryakant',
          'caller_role': 'CUSTOMER',
          'callee_id': 'w-ring-2',
          'callee_name': 'Devesh',
          'callee_role': 'WORKER',
          'service_name': 'Fan Repair',
          'status': 'ringing',
          'sdp_offer': {'type': 'offer', 'sdp': 'mock-offer'},
          'started_at': DateTime.now().toIso8601String(),
        },
        currentUserRole: CommunicationRole.worker,
      );
      await tester.pump();
      expect(VoiceCallRingtoneService.instance.isPlaying, isTrue);

      await InAppVoiceCallService.instance.declineIncomingCall();
      await tester.pump(const Duration(milliseconds: 200));
      expect(VoiceCallRingtoneService.instance.isPlaying, isFalse);
    });

    testWidgets('Buffers caller ICE candidates received before acceptIncomingCall and deduplicates them', (tester) async {
      final mockTransport = MockVoiceCallTransport();
      InAppVoiceCallService.instance.setTransportFactoryForTesting(() => mockTransport);

      SharedBookingStore.instance.addExternalBooking({
        'id': 'b-ice-buffer-1',
        'status': 'inProgress',
        'customer_id': 'cust-ice-1',
        'customer_name': 'Rohan',
        'worker_id': 'w-ice-1',
        'worker_name': 'Devesh',
        'service_name': 'MCB Fix',
      });

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: NotificationService.navigatorKey,
          home: const Scaffold(body: Center(child: Text('Ready'))),
        ),
      );

      final cand1 = {
        'candidate': 'candidate:1 1 UDP 2122252543 192.168.1.10 50000 typ host',
        'sdpMid': '0',
        'sdpMLineIndex': 0,
      };
      final cand2 = {
        'candidate': 'candidate:2 1 UDP 1686052607 49.36.1.20 51000 typ srflx',
        'sdpMid': '0',
        'sdpMLineIndex': 0,
      };

      await InAppVoiceCallService.instance.simulateIncomingCallForTesting(
        {
          'id': 'call-ice-buffer-1',
          'booking_id': 'b-ice-buffer-1',
          'caller_id': 'cust-ice-1',
          'caller_name': 'Rohan',
          'caller_role': 'CUSTOMER',
          'callee_id': 'w-ice-1',
          'callee_name': 'Devesh',
          'callee_role': 'WORKER',
          'service_name': 'MCB Fix',
          'status': 'ringing',
          'sdp_offer': {'type': 'offer', 'sdp': 'mock-offer-ice'},
          'caller_ice_candidates': [cand1],
          'started_at': DateTime.now().toIso8601String(),
        },
        currentUserRole: CommunicationRole.worker,
      );
      await tester.pump();

      // Simulate extra Broadcast ICE candidate and a duplicate before tapping Accept
      await InAppVoiceCallService.instance.handleRemoteIceSignalForTesting(cand2);
      await InAppVoiceCallService.instance.handleRemoteIceSignalForTesting(cand1);

      expect(mockTransport.receivedIceCandidates, isEmpty);

      await InAppVoiceCallService.instance.acceptIncomingCall();
      await tester.pump(const Duration(milliseconds: 50));

      expect(VoiceCallRingtoneService.instance.isPlaying, isFalse);
      expect(mockTransport.receivedIceCandidates.length, 2);
      expect(mockTransport.receivedIceCandidates[0]['candidate'], cand1['candidate']);
      expect(mockTransport.receivedIceCandidates[1]['candidate'], cand2['candidate']);

      await InAppVoiceCallService.instance.endCall();
      await tester.pump(const Duration(milliseconds: 1400));
    });
  });
}
