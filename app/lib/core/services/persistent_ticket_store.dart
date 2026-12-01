import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'local_storage_service.dart';

class PersistentTicketStore {
  static const String _storageKey = 'shramsetu_area_change_tickets_v1';
  static const String _skillStorageKey = 'shramsetu_skill_change_tickets_v1';
  static const String _bankStorageKey = 'shramsetu_bank_change_requests_v1';
  static List<Map<String, dynamic>>? _cachedTickets;
  static List<Map<String, dynamic>>? _cachedSkillTickets;
  static List<Map<String, dynamic>>? _cachedBankRequests;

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

  static void _loadSkillTicketsFromStorage() {
    try {
      final raw = LocalStorageService.getString(_skillStorageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _cachedSkillTickets = decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
          return;
        }
      }
    } catch (e) {
      debugPrint('[PersistentTicketStore] skill load note: $e');
    }
    _cachedSkillTickets = [];
  }

  static Future<void> _saveSkillTicketsToStorage() async {
    try {
      if (_cachedSkillTickets != null) {
        LocalStorageService.setString(_skillStorageKey, jsonEncode(_cachedSkillTickets));
      }
    } catch (e) {
      debugPrint('[PersistentTicketStore] skill save note: $e');
    }
  }

  static Future<List<Map<String, dynamic>>> getSkillTickets({String? federationId}) async {
    if (_cachedSkillTickets == null) {
      _loadSkillTicketsFromStorage();
    }
    var list = List<Map<String, dynamic>>.from(_cachedSkillTickets!);
    if (federationId != null && federationId.isNotEmpty) {
      list = list.where((t) => t['federation_id'] == federationId).toList();
    }
    return list;
  }

  static Future<void> addSkillTicket(Map<String, dynamic> ticket) async {
    if (_cachedSkillTickets == null) {
      _loadSkillTicketsFromStorage();
    }
    _cachedSkillTickets!.removeWhere((t) => t['id'] == ticket['id']);
    _cachedSkillTickets!.insert(0, ticket);
    await _saveSkillTicketsToStorage();
  }

  static Future<void> resolveSkillTicket({
    required String ticketId,
    required String workerId,
    required bool isApproved,
    required String requestedTrade,
    required String requestedSkill,
    String? remarks,
  }) async {
    if (_cachedSkillTickets == null) {
      _loadSkillTicketsFromStorage();
    }
    bool matched = false;
    for (int i = 0; i < _cachedSkillTickets!.length; i++) {
      final t = _cachedSkillTickets![i];
      if (t['id'] == ticketId || (t['worker_id'] == workerId && t['status'] == 'PENDING')) {
        _cachedSkillTickets![i] = {
          ...t,
          'status': isApproved ? 'APPROVED' : 'REJECTED',
          'admin_remarks': remarks ?? (isApproved ? 'Certificate verified and skill updated' : 'Rejected by Administrator'),
          'resolved_at': DateTime.now().toIso8601String(),
        };
        matched = true;
      }
    }
    if (!matched) {
      _cachedSkillTickets!.insert(0, {
        'id': ticketId,
        'worker_id': workerId,
        'requested_trade': requestedTrade,
        'requested_skill': requestedSkill,
        'status': isApproved ? 'APPROVED' : 'REJECTED',
        'admin_remarks': remarks,
        'resolved_at': DateTime.now().toIso8601String(),
        'created_at': DateTime.now().toIso8601String(),
      });
    }
    await _saveSkillTicketsToStorage();
  }

  static void _loadBankRequestsFromStorage() {
    try {
      final raw = LocalStorageService.getString(_bankStorageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _cachedBankRequests = decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
          return;
        }
      }
    } catch (e) {
      debugPrint('[PersistentTicketStore] bank load note: $e');
    }
    _cachedBankRequests = [];
  }

  static Future<void> _saveBankRequestsToStorage() async {
    try {
      if (_cachedBankRequests != null) {
        LocalStorageService.setString(_bankStorageKey, jsonEncode(_cachedBankRequests));
      }
    } catch (e) {
      debugPrint('[PersistentTicketStore] bank save note: $e');
    }
  }

  static Future<List<Map<String, dynamic>>> getBankRequests({String? federationId}) async {
    if (_cachedBankRequests == null) {
      _loadBankRequestsFromStorage();
    }
    var list = List<Map<String, dynamic>>.from(_cachedBankRequests!);
    if (federationId != null && federationId.isNotEmpty) {
      list = list.where((t) => t['federation_id'] == federationId).toList();
    }
    return list;
  }

  static Future<void> upsertBankRequest(Map<String, dynamic> request) async {
    if (_cachedBankRequests == null) {
      _loadBankRequestsFromStorage();
    }
    final wid = request['worker_id']?.toString();
    _cachedBankRequests!.removeWhere((r) => r['id'] == request['id'] || (wid != null && r['worker_id'] == wid && r['status'] == 'PENDING'));
    _cachedBankRequests!.insert(0, request);
    await _saveBankRequestsToStorage();
  }

  static Future<void> resolveBankRequest({
    required String requestId,
    required String workerId,
    required String status,
    String? remarks,
  }) async {
    if (_cachedBankRequests == null) {
      _loadBankRequestsFromStorage();
    }
    final norm = status.trim().toUpperCase();
    bool matched = false;
    for (int i = 0; i < _cachedBankRequests!.length; i++) {
      final r = _cachedBankRequests![i];
      if (r['id'] == requestId || r['worker_id'] == workerId) {
        _cachedBankRequests![i] = {
          ...r,
          'status': norm,
          if (remarks != null && remarks.isNotEmpty) 'admin_remarks': remarks,
          'resolved_at': DateTime.now().toIso8601String(),
          'updated_at': DateTime.now().toIso8601String(),
        };
        matched = true;
      }
    }
    if (!matched) {
      _cachedBankRequests!.insert(0, {
        'id': requestId,
        'worker_id': workerId,
        'status': norm,
        if (remarks != null && remarks.isNotEmpty) 'admin_remarks': remarks,
        'resolved_at': DateTime.now().toIso8601String(),
        'created_at': DateTime.now().toIso8601String(),
      });
    }
    await _saveBankRequestsToStorage();
  }
}
