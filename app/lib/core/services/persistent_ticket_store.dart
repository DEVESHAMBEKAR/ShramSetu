import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'local_storage_service.dart';

class PersistentTicketStore {
  static const String _storageKey = 'shramsetu_area_change_tickets_v1';
  static List<Map<String, dynamic>>? _cachedTickets;

  /// Default baseline tickets if no local storage exists yet.
  /// Uses real Supabase worker IDs so updates immediately map to live records.
  static final List<Map<String, dynamic>> _defaultTickets = [
    {
      'id': 'TKT-AREA-101',
      'worker_id': '19b8e615-d600-4945-8ecf-173a6e6d079e', // Real Devesh UUID in Supabase
      'worker_name': 'Devesh',
      'worker_trade': 'Plumbing & Pipe Fitting',
      'federation_id': '11111111-0000-0000-0000-000000000001',
      'federation_name': 'Pune District Labour Cooperative Federation',
      'current_areas': ['Katraj & Dhankawadi, Pune'],
      'requested_areas': ['Katraj & Dhankawadi, Pune', 'Sinhagad Road', 'Kothrud, Pune'],
      'reason': 'Customer volume surging in Sinhagad Road and Kothrud sectors. Requesting territory expansion.',
      'status': 'PENDING',
      'created_at': DateTime.now().subtract(const Duration(hours: 3)).toIso8601String(),
    },
    {
      'id': 'TKT-AREA-102',
      'worker_id': 'f3af7b05-79f8-43e7-a0ea-7bde1c218b72', // Real Dev UUID in Supabase
      'worker_name': 'Dev',
      'worker_trade': 'Electrician',
      'federation_id': '55555555-0000-0000-0000-000000000005',
      'federation_name': 'Nagpur District Shramik Cooperative Union',
      'current_areas': ['Sadar & Civil Lines, Nagpur'],
      'requested_areas': ['Sadar & Civil Lines, Nagpur', 'Dharampeth, Nagpur', 'Sitabuldi, Nagpur'],
      'reason': 'Expanding operating locality across core Nagpur commercial belt.',
      'status': 'PENDING',
      'created_at': DateTime.now().subtract(const Duration(days: 1)).toIso8601String(),
    },
  ];

  static Future<List<Map<String, dynamic>>> getTickets({String? federationId}) async {
    if (_cachedTickets == null) {
      _loadFromStorage();
    }

    var list = List<Map<String, dynamic>>.from(_cachedTickets!);
    if (federationId != null && federationId.isNotEmpty) {
      list = list.where((t) => t['federation_id'] == federationId).toList();
    }
    return list;
  }

  static Future<void> addTicket(Map<String, dynamic> ticket) async {
    if (_cachedTickets == null) {
      _loadFromStorage();
    }
    _cachedTickets!.removeWhere((t) => t['id'] == ticket['id']);
    _cachedTickets!.insert(0, ticket);
    await _saveToStorage();
  }

  static Future<void> resolveTicket({
    required String ticketId,
    required String workerId,
    required bool isApproved,
    required List<String> approvedAreas,
    String? remarks,
  }) async {
    if (_cachedTickets == null) {
      _loadFromStorage();
    }

    bool matched = false;
    for (int i = 0; i < _cachedTickets!.length; i++) {
      final t = _cachedTickets![i];
      final matchesTicketId = t['id'] == ticketId;
      final matchesWorker = t['worker_id'] == workerId ||
          (workerId == '19b8e615-d600-4945-8ecf-173a6e6d079e' && t['worker_id'] == 'ambekar-devesh-pune-uid') ||
          (workerId == 'ambekar-devesh-pune-uid' && t['worker_id'] == '19b8e615-d600-4945-8ecf-173a6e6d079e');

      if (matchesTicketId || matchesWorker) {
        _cachedTickets![i] = {
          ...t,
          'status': isApproved ? 'APPROVED' : 'REJECTED',
          'admin_remarks': remarks ?? (isApproved ? 'Approved by Administrator' : 'Rejected by Administrator'),
          'resolved_at': DateTime.now().toIso8601String(),
          if (isApproved && approvedAreas.isNotEmpty) 'approved_areas': approvedAreas,
        };
        matched = true;
      }
    }

    if (!matched) {
      _cachedTickets!.insert(0, {
        'id': ticketId,
        'worker_id': workerId,
        'status': isApproved ? 'APPROVED' : 'REJECTED',
        'requested_areas': approvedAreas,
        'approved_areas': approvedAreas,
        'admin_remarks': remarks,
        'resolved_at': DateTime.now().toIso8601String(),
        'created_at': DateTime.now().toIso8601String(),
      });
    }

    await _saveToStorage();
  }

  static void _loadFromStorage() {
    try {
      final raw = LocalStorageService.getString(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _cachedTickets = decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
          return;
        }
      }
    } catch (e) {
      debugPrint('[PersistentTicketStore] load note: $e');
    }
    _cachedTickets = List<Map<String, dynamic>>.from(_defaultTickets);
  }

  static Future<void> _saveToStorage() async {
    try {
      if (_cachedTickets != null) {
        LocalStorageService.setString(_storageKey, jsonEncode(_cachedTickets));
      }
    } catch (e) {
      debugPrint('[PersistentTicketStore] save note: $e');
    }
  }
}
