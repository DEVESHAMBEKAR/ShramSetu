import 'dart:async';
import 'dart:convert';
import '../../features/worker/data/models/worker_models.dart';
import '../config/app_config.dart';
import 'lifecycle_notification_service.dart';
import 'local_storage_service.dart';

/// Single source of truth for mock & demo booking state across Customer, Worker, and Admin.
/// Uses a broadcast stream to synchronize state changes across roles in real-time.
class SharedBookingStore {
  static final SharedBookingStore instance = SharedBookingStore._internal();

  factory SharedBookingStore() => instance;

  SharedBookingStore._internal() {
    _initDefaultBookings();
    _loadFromLocalStorage();
  }

  final List<Map<String, dynamic>> _bookings = [];
  final StreamController<void> _changeController = StreamController<void>.broadcast();
  bool _loadedFromStorage = false;

  Stream<void> get onChange => _changeController.stream;

  void _loadFromLocalStorage({bool force = false}) {
    if (_loadedFromStorage && !force) return;
    _loadedFromStorage = true;
    // In live Supabase mode, do not load stale mock bookings from localStorage.
    if (AppConfig.isSupabaseInitialized && !AppConfig.useMockData) return;
    try {
      final jsonStr = LocalStorageService.getString('persisted_shared_bookings');
      if (jsonStr != null && jsonStr.isNotEmpty) {
        final decoded = jsonDecode(jsonStr);
        if (decoded is List) {
          final Map<String, Map<String, dynamic>> map = {};
          for (final b in _bookings) {
            final id = b['id']?.toString() ?? '';
            if (id.isNotEmpty) map[id] = Map<String, dynamic>.from(b);
          }
          for (final item in decoded) {
            if (item is Map) {
              final mapItem = Map<String, dynamic>.from(item);
              final id = mapItem['id']?.toString() ?? '';
              if (id.isNotEmpty) {
                if (!map.containsKey(id)) {
                  map[id] = mapItem;
                } else {
                  map[id]!.addAll(mapItem);
                }
              }
            }
          }
          _bookings.clear();
          _bookings.addAll(map.values);
        }
      }
    } catch (_) {}
  }

  void _persistToLocalStorage() {
    if (AppConfig.isSupabaseInitialized && !AppConfig.useMockData) return;
    try {
      LocalStorageService.setString('persisted_shared_bookings', jsonEncode(_bookings));
    } catch (_) {}
  }

  void _initDefaultBookings() {
    _bookings.clear();
    // Only pre-seed demo bookings in mock or unit-test mode where Supabase is absent.
    // Live mode strictly reflects database records without ghost dummy bookings.
    if (!AppConfig.isSupabaseInitialized || AppConfig.useMockData) {
      _seedDemoBookings();
    }
  }

  void _seedDemoBookings() {
    _bookings.add({
      'id': 'j1',
      'worker_id': 'w1',
      'customer_id': 'mock-customer-1',
      'customer_name': 'Ananya Sharma',
      'customer_phone': '+91 91234 56789',
      'customer_location': 'Flat 402, Sai Shraddha Apts, Paud Road, Kothrud',
      'service_id': 'c2',
      'service_name': 'Plumbing Inspection & Tap Repair',
      'scheduled_date': 'Today',
      'scheduled_time': '11:00 AM',
      'base_amount': 399.0,
      'labor_allowance': 86.0,
      'distance_km': 1.8,
      'status': BookingStatus.onTheWay.toDbString(),
      'otp': '8492',
      'payment_method': 'RAZORPAY',
      'notes': 'Kitchen sink faucet leaking steadily.',
      'created_at': 'Just now',
      'services': {
        'id': 'c2',
        'name': 'Plumbing Inspection & Tap Repair',
        'description': 'Includes standard gasket replacement + pressure test',
        'category': 'Plumbing',
      },
      'workers': {
        'id': 'w1',
        'rating': 4.8,
        'completed_jobs': 184,
        'location_tag': 'Sector 4, Kothrud',
        'experience_years': 6,
        'is_union_gold': true,
        'is_coop_master': true,
        'worker_status': 'ACTIVE',
        'users': {
          'full_name': 'Rahul Patil',
          'phone': '+91 98765 43210',
          'avatar_url': 'https://lh3.googleusercontent.com/aida-public/AB6AXuCFWmnrpgJ4kd56nQH1OgpgB-Go8-4UJrte6eOqT6EXAvAeIC-ldV519i-40O0beZWiHN1I8tEP73Fgfr5k494CA9lm4PpYPy4-GUwbsZBPVsdV5iUEJG5mTHa9vUJlAyqPgr8sNunCXE3JpT34qQKh5p-pL5Rc7v98w1BlDg8ls00g9yw6owMLyeUPWbh9_dF_WmJtMZKum-FX-vv0YUZdr5X6RhdMkEICHMX_9eibi7oiEEgKDe9hJw',
        }
      },
      'addresses': {
        'id': 'mock_addr_1',
        'address_line': 'Flat 402, Sai Shraddha Apts, Paud Road',
        'area': 'Kothrud',
        'city': 'Pune',
        'state': 'Maharashtra',
        'postal_code': '411038',
      }
    });
  }

  // ─────────────────────── Customer Methods ───────────────────────

  Future<String> createBooking({
    required String workerId,
    required String serviceId,
    required String serviceName,
    required String workerName,
    required String scheduledDate,
    required String scheduledTime,
    required double amount,
    String? customerId,
    String? customerName,
    String? customerPhone,
    String? customerLocation,
    String? addressId,
    String? notes,
    String bookingType = 'NORMAL',
    String paymentMethod = 'RAZORPAY',
    String? status,
    String? otp,
  }) async {
    final newId = 'bk_${DateTime.now().millisecondsSinceEpoch}';
    final effectiveCustomerId = customerId ?? 'mock-customer-1';
    final effectiveCustomerName = (customerName != null && customerName.isNotEmpty) ? customerName : 'Priya Sharma';
    final generatedOtp = otp ?? (1000 + DateTime.now().millisecond % 9000).toString();

    final bookingMap = <String, dynamic>{
      'id': newId,
      'worker_id': workerId,
      'worker_name': workerName,
      'customer_id': effectiveCustomerId,
      'customer_name': effectiveCustomerName,
      'customer_phone': customerPhone ?? '+91 98765 43210',
      'customer_location': customerLocation ?? '45 Deccan Gymkhana Road, Pune',
      'service_id': serviceId,
      'service_name': serviceName,
      'scheduled_date': scheduledDate,
      'scheduled_time': scheduledTime,
      'base_amount': amount,
      'booking_type': bookingType,
      'payment_method': paymentMethod,
      'labor_allowance': 50.0,
      'distance_km': 1.4,
      'status': status ?? BookingStatus.pending.toDbString(),
      'otp': generatedOtp,
      'notes': notes ?? '',
      'created_at': 'Just now',
      'services': {
        'id': serviceId,
        'name': serviceName,
        'description': 'Certified repair & maintenance',
        'category': 'Home Maintenance',
      },
      'workers': {
        'id': workerId,
        'rating': 4.8,
        'completed_jobs': 126,
        'location_tag': 'Kothrud, Pune',
        'experience_years': 6,
        'is_union_gold': true,
        'is_coop_master': true,
        'worker_status': 'ACTIVE',
        'users': {
          'full_name': workerName,
          'phone': '+91 98000 12345',
          'avatar_url': null,
        }
      },
      'addresses': {
        'id': addressId ?? 'addr_${DateTime.now().millisecondsSinceEpoch}',
        'address_line': customerLocation ?? '45 Deccan Gymkhana Road',
        'area': 'Deccan',
        'city': 'Pune',
        'state': 'Maharashtra',
        'postal_code': '411004',
      }
    };

    _bookings.insert(0, bookingMap);
    _changeController.add(null);

    // Notify both Customer & Worker via multi-channel LifecycleNotificationService
    try {
      LifecycleNotificationService.instance.notifyOrderPlaced(
        bookingId: newId,
        customerId: effectiveCustomerId,
        customerName: effectiveCustomerName,
        customerPhone: customerPhone,
        workerId: workerId,
        workerName: workerName,
        serviceName: serviceName,
        scheduledDate: scheduledDate,
        scheduledTime: scheduledTime,
        amount: amount,
        otp: generatedOtp,
        customerLocation: customerLocation,
      );
    } catch (_) {}

    return newId;
  }

  List<Map<String, dynamic>> getCustomerBookings({String? customerId}) {
    _loadFromLocalStorage();
    return List<Map<String, dynamic>>.from(_bookings);
  }

  Stream<List<Map<String, dynamic>>> watchCustomerBookings({String? customerId}) async* {
    yield getCustomerBookings(customerId: customerId);
    yield* _changeController.stream.map((_) => getCustomerBookings(customerId: customerId));
  }

  Map<String, dynamic>? getBookingDetails(String bookingId) {
    _loadFromLocalStorage();
    final index = _bookings.indexWhere((b) => (b['id']?.toString() ?? '') == bookingId.toString());
    if (index != -1) return Map<String, dynamic>.from(_bookings[index]);
    if (AppConfig.useMockData || !AppConfig.isSupabaseInitialized) {
      return {
        'id': bookingId,
        'status': 'onTheWay',
        'scheduled_date': '2023-11-01',
        'scheduled_time': '10:00 AM',
        'base_amount': 450.0,
        'labor_allowance': 35.0,
        'distance_km': 1.4,
        'otp': '8492',
        'notes': 'Tap leakage repair',
        'customer_id': 'mock-customer-1',
        'services': {
          'id': 'c1',
          'name': 'Plumbing Inspection & Tap Leakage Repair',
          'description': 'Includes standard gasket replacement + pressure test',
          'category': 'Plumbing',
        },
        'workers': {
          'id': 'w1',
          'rating': 4.8,
          'completed_jobs': 342,
          'location_tag': 'Kothrud Stand',
          'experience_years': 8,
          'is_union_gold': true,
          'is_coop_master': true,
          'worker_status': 'ACTIVE',
          'users': {
            'full_name': 'Rahul Patil',
            'phone': '+91 98000 12345',
            'avatar_url': null,
          }
        },
        'addresses': {
          'id': 'addr_1',
          'address_line': 'Flat 402, Sai Shraddha Apts, Paud Road',
          'area': 'Kothrud',
          'city': 'Pune',
          'state': 'Maharashtra',
          'postal_code': '411038',
        }
      };
    }
    return null;
  }

  Stream<Map<String, dynamic>?> watchBookingDetails(String bookingId) async* {
    yield getBookingDetails(bookingId);
    yield* _changeController.stream.map((_) => getBookingDetails(bookingId));
  }

  Future<bool> cancelBooking(String bookingId, {String? reason}) async {
    final index = _bookings.indexWhere((b) => b['id'] == bookingId);
    if (index != -1) {
      _bookings[index]['status'] = BookingStatus.cancelled.toDbString();
      _bookings[index]['cancellation_reason'] = reason ?? 'Cancelled by user';
      _bookings[index]['cancelled_by'] = 'CUSTOMER';
      _bookings[index]['cancelled_at'] = DateTime.now().toIso8601String();
      _changeController.add(null);

      // Notify Customer & Worker
      final workerId = _bookings[index]['worker_id'] as String? ?? '';
      final custId = _bookings[index]['customer_id'] as String? ?? '';
      final sName = _bookings[index]['service_name']?.toString() ?? 'Service';
      if (workerId.isNotEmpty || custId.isNotEmpty) {
        try {
          LifecycleNotificationService.instance.notifyBookingStageChanged(
            bookingId: bookingId,
            statusKey: 'cancelled',
            serviceName: sName,
            customerId: custId,
            workerId: workerId,
            note: reason,
          );
        } catch (_) {}
      }
    }
    return true;
  }

  Future<bool> rescheduleBooking(
    String bookingId, {
    required String newDate,
    required String newTime,
    String? addressId,
    String? notes,
  }) async {
    final index = _bookings.indexWhere((b) => b['id'] == bookingId);
    if (index != -1) {
      _bookings[index]['previous_scheduled_date'] = _bookings[index]['scheduled_date'];
      _bookings[index]['previous_scheduled_time'] = _bookings[index]['scheduled_time'];
      _bookings[index]['scheduled_date'] = newDate;
      _bookings[index]['scheduled_time'] = newTime;
      _bookings[index]['rescheduled_at'] = DateTime.now().toIso8601String();
      if (notes != null && notes.isNotEmpty) {
        _bookings[index]['notes'] = notes;
      }
      _changeController.add(null);

      // Notify Customer & Worker
      final workerId = _bookings[index]['worker_id'] as String? ?? '';
      final custId = _bookings[index]['customer_id'] as String? ?? '';
      final sName = _bookings[index]['service_name']?.toString() ?? 'Service';
      if (workerId.isNotEmpty || custId.isNotEmpty) {
        try {
          LifecycleNotificationService.instance.notifyBookingStageChanged(
            bookingId: bookingId,
            statusKey: 'rescheduled',
            serviceName: sName,
            customerId: custId,
            workerId: workerId,
            note: 'Updated schedule: $newDate at $newTime.',
          );
        } catch (_) {}
      }
      return true;
    }
    return false;
  }

  // ─────────────────────── Worker Methods ───────────────────────

  List<JobRequest> getWorkerBookings({String? workerId}) {
    _loadFromLocalStorage();
    return _bookings.map((b) {
      final status = BookingStatus.fromDbString(b['status'] as String?);
      final rawBase = b['base_amount'] ?? b['amount'];
      final base = (rawBase is num)
          ? rawBase.toDouble()
          : (double.tryParse(rawBase?.toString() ?? '') ?? 358.0);
      final rawAllow = b['labor_allowance'];
      final allowance = (rawAllow is num)
          ? rawAllow.toDouble()
          : (double.tryParse(rawAllow?.toString() ?? '') ?? 35.0);
      final dist = b['distance_km'] != null ? '${b['distance_km']} km' : '1.8 km';

      final serviceMap = (b['services'] is Map) ? b['services'] as Map : null;
      final resolvedService = b['service_name']?.toString() ??
          serviceMap?['name']?.toString() ??
          'Plumbing Service';

      final workerMap = (b['workers'] is Map) ? b['workers'] as Map : null;
      final workerUserMap = (workerMap?['users'] is Map) ? workerMap!['users'] as Map : null;
      final resolvedWorker = b['worker_name']?.toString() ??
          workerUserMap?['full_name']?.toString() ??
          'Devesh';

      return JobRequest(
        id: b['id']?.toString() ?? '',
        customerId: b['customer_id']?.toString() ?? 'mock-customer-1',
        customerName: b['customer_name']?.toString() ?? 'Customer',
        customerLocation: b['customer_location']?.toString() ?? 'Vadgaon Budruk, Sinhagad Road',
        customerPhone: b['customer_phone']?.toString() ?? '+91 98000 00000',
        serviceName: resolvedService,
        date: b['scheduled_date']?.toString() ?? 'Today',
        time: b['scheduled_time']?.toString() ?? '10:00 AM',
        baseAmount: base,
        laborAllowance: allowance,
        status: status,
        distanceKm: dist,
        createdAt: b['created_at']?.toString() ?? 'Recently',
        workerId: (b['worker_id']?.toString().isNotEmpty == true)
            ? b['worker_id'].toString()
            : '19b8e615-d600-4945-8ecf-173a6e6d079e',
        workerName: resolvedWorker,
        federationRefId: b['federation_ref_id']?.toString(),
        federationName: b['federation_name']?.toString(),
        paymentMethod: b['payment_method']?.toString() ?? 'CASH',
        otp: b['otp']?.toString() ?? '8492',
      );
    }).toList();
  }

  Stream<List<JobRequest>> watchWorkerBookings({String? workerId}) async* {
    yield getWorkerBookings(workerId: workerId);
    yield* _changeController.stream.map((_) => getWorkerBookings(workerId: workerId));
  }

  void addExternalBooking(Map<String, dynamic> booking, {bool notify = true}) {
    final id = booking['id']?.toString();
    if (id == null) return;

    _loadFromLocalStorage();

    final entry = Map<String, dynamic>.from(booking);

    // Ensure nested services map exists
    if (!entry.containsKey('services') || entry['services'] == null) {
      entry['services'] = {
        'id': entry['service_id'] ?? 'c2',
        'name': entry['service_name'] ?? 'Plumbing Service',
        'description': entry['notes'] ?? 'Professional Service',
      };
    }

    // Ensure nested workers map exists
    if (!entry.containsKey('workers') || entry['workers'] == null) {
      entry['workers'] = {
        'id': entry['worker_id'] ?? '19b8e615-d600-4945-8ecf-173a6e6d079e',
        'rating': 4.9,
        'completed_jobs': 24,
        'location_tag': 'Pune Central Guild',
        'users': {
          'full_name': entry['worker_name'] ?? 'Devesh',
          'phone': entry['worker_phone'] ?? '+91 86682 66766',
        },
      };
    }

    // Ensure nested addresses map exists
    if (!entry.containsKey('addresses') || entry['addresses'] == null) {
      entry['addresses'] = {
        'id': entry['address_id'] ?? 'addr_1',
        'address_line': entry['customer_location'] ?? 'Vadgaon Budruk, Sinhagad Road',
        'area': 'Vadgaon Budruk',
        'city': 'Pune',
      };
    }

    final index = _bookings.indexWhere((b) => b['id'] == id);
    if (index != -1) {
      _bookings[index].addAll(entry);
    } else {
      _bookings.insert(0, entry);
    }
    _persistToLocalStorage();
    if (notify) {
      _changeController.add(null);
    }
  }

  Future<bool> updateBookingStatus(String bookingId, BookingStatus newStatus) async {
    _loadFromLocalStorage();
    final index = _bookings.indexWhere((b) => b['id'] == bookingId);
    if (index != -1) {
      _bookings[index]['status'] = newStatus.toDbString();
    } else {
      _bookings.add({
        'id': bookingId,
        'status': newStatus.toDbString(),
        'customer_id': 'mock-customer-1',
      });
    }

    _persistToLocalStorage();

    // Gateway escrow payments are NOT auto-released on job completion;
    // they stay held at the main gateway until manually released weekly by Federation Admin.
    // Cash orders are settled on site and never enter escrow payout release.
    _changeController.add(null);

    // Send stage-specific lifecycle alerts to customer & worker when running locally/mock
    final targetIndex = index != -1 ? index : (_bookings.length - 1);
    final row = _bookings[targetIndex];
    final customerId = row['customer_id'] as String? ?? '';
    final workerId = row['worker_id'] as String? ?? '';
    final sName = row['service_name']?.toString() ??
        (row['services'] is Map ? (row['services'] as Map)['name']?.toString() : null) ??
        'your service';
    final wName = row['worker_name']?.toString();
    final cName = row['customer_name']?.toString();
    final amountVal = (row['base_amount'] is num) ? (row['base_amount'] as num).toDouble() : null;
    if (AppConfig.useMockData && (customerId.isNotEmpty || workerId.isNotEmpty)) {
      try {
        LifecycleNotificationService.instance.notifyBookingStageChanged(
          bookingId: bookingId,
          statusKey: newStatus.toDbString(),
          serviceName: sName,
          customerId: customerId,
          customerName: cName,
          workerId: workerId,
          workerName: wName,
          amount: amountVal,
        );
      } catch (_) {}
    }

    return true;
  }

  Future<bool> updateBookingDetails(
    String bookingId, {
    BookingStatus? status,
    String? scheduledDate,
    String? scheduledTime,
    String? notes,
  }) async {
    final index = _bookings.indexWhere((b) => b['id'] == bookingId);
    if (index != -1) {
      if (status != null) _bookings[index]['status'] = status.toDbString();
      if (scheduledDate != null) _bookings[index]['scheduled_date'] = scheduledDate;
      if (scheduledTime != null) _bookings[index]['scheduled_time'] = scheduledTime;
      if (notes != null) _bookings[index]['notes'] = notes;
      _changeController.add(null);
      return true;
    }
    return false;
  }

  Future<bool> updatePaymentMethod(String bookingId, String paymentMethod) async {
    _loadFromLocalStorage();
    final index = _bookings.indexWhere((b) => (b['id']?.toString() ?? '') == bookingId);
    if (index != -1) {
      _bookings[index]['payment_method'] = paymentMethod;
      if (paymentMethod.toUpperCase() != 'CASH') {
        _bookings[index]['payment_status'] = 'PAID';
      }
      _persistToLocalStorage();
      _changeController.add(null);
      return true;
    }
    return false;
  }

  Map<String, dynamic>? getBookingById(String bookingId) {
    _loadFromLocalStorage();
    final index = _bookings.indexWhere((b) => (b['id']?.toString() ?? '') == bookingId.toString());
    if (index != -1) return Map<String, dynamic>.from(_bookings[index]);
    return null;
  }


  // ─────────────────────── Admin Methods ───────────────────────

  List<JobRequest> getAllBookings() => getWorkerBookings();

  Stream<List<JobRequest>> watchAllBookings() => watchWorkerBookings();

  void resetDemoData() {
    _bookings.clear();
    _seedDemoBookings();
    _changeController.add(null);
  }
}
