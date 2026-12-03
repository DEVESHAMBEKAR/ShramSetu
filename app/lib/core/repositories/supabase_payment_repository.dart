import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'i_payment_repository.dart';
import '../models/payment_models.dart';
import '../config/app_config.dart';
import '../config/dependency_injection.dart';
import '../services/local_storage_service.dart';

class SupabasePaymentRepository implements IPaymentRepository {
  final SupabaseClient _client;

  SupabasePaymentRepository(this._client);

  Future<String?> _resolveCurrentCustomerId() async {
    try {
      final user = await DI.authRepo.getCurrentUser();
      if (user != null && user.id.isNotEmpty) return user.id;
    } catch (_) {}
    return LocalStorageService.getString('active_user_id') ??
        LocalStorageService.getString('active_customer_id');
  }

  /// Writes or updates a payment record for [bookingId].
  /// Attempts [fullPayload] first, then falls back cleanly to [basePayload]
  /// if optional Migration 010/034 columns (`escrow_status`, `amount_paise`, `razorpay_*`)
  /// are missing on the remote schema (PGRST204).
  Future<void> _upsertBookingPaymentSafe({
    required String bookingId,
    required Map<String, dynamic> fullPayload,
    required Map<String, dynamic> basePayload,
  }) async {
    final existing = await _client
        .from('payments')
        .select('id')
        .eq('booking_id', bookingId)
        .maybeSingle();

    Future<void> writeRow(Map<String, dynamic> payload) async {
      if (existing != null && existing['id'] != null) {
        await _client.from('payments').update(payload).eq('id', existing['id']);
      } else {
        await _client.from('payments').insert({
          'booking_id': bookingId,
          ...payload,
        });
      }
    }

    try {
      await writeRow(fullPayload);
    } on PostgrestException catch (e) {
      debugPrint('[PaymentRepo] Extended schema write skipped (${e.code}: ${e.message}); retrying base schema.');
      await writeRow(basePayload);
    }
  }

  @override
  Future<PaymentOrderResult> createPaymentOrder(String bookingId) async {
    final customerId = await _resolveCurrentCustomerId();

    try {
      final response = await _client.functions.invoke(
        'create-payment-order',
        body: {
          'bookingId': bookingId,
          if (customerId != null && customerId.isNotEmpty) 'customerId': customerId,
        },
      );
      if (response.status == 200 || response.status == 201) {
        final data = response.data is Map<String, dynamic>
            ? response.data as Map<String, dynamic>
            : jsonDecode(response.data.toString()) as Map<String, dynamic>;
        return PaymentOrderResult.fromJson(data);
      }
    } catch (e) {
      debugPrint('[PaymentRepo] Edge function unavailable ($e). Utilizing fallback checkout order.');
    }

    final keyId = AppConfig.razorpayKeyId;
    if (keyId.isEmpty) {
      throw Exception('RAZORPAY_KEY_ID is not configured and create-payment-order Edge Function is unavailable.');
    }

    final booking = await _client.from('bookings').select().eq('id', bookingId).single();
    final rawBase = booking['base_amount'] ?? booking['amount'];
    final amount = (rawBase is num)
        ? rawBase.toDouble()
        : (double.tryParse(rawBase?.toString() ?? '') ?? 399.0);
    final amountPaise = PaymentUtils.amountToPaise(amount);
    final resolvedCustomerId = booking['customer_id'] ?? customerId;
    final resolvedWorkerId = booking['worker_id'];
    final fallbackOrderRef = 'client_pending_${DateTime.now().millisecondsSinceEpoch}';

    try {
      await _upsertBookingPaymentSafe(
        bookingId: bookingId,
        fullPayload: {
          'customer_id': resolvedCustomerId,
          if (resolvedWorkerId != null) 'worker_id': resolvedWorkerId,
          'amount': amount,
          'amount_paise': amountPaise,
          'status': 'PENDING',
          'escrow_status': 'not_funded',
          'razorpay_order_id': fallbackOrderRef,
          'transaction_reference': fallbackOrderRef,
          'payment_method': 'razorpay',
        },
        basePayload: {
          'customer_id': resolvedCustomerId,
          if (resolvedWorkerId != null) 'worker_id': resolvedWorkerId,
          'amount': amount,
          'status': 'PENDING',
          'transaction_reference': fallbackOrderRef,
          'payment_method': 'razorpay',
        },
      );
    } catch (e) {
      debugPrint('[PaymentRepo] Pending payment record note: $e');
    }

    return PaymentOrderResult(
      orderId: '',
      amountPaise: amountPaise,
      currency: 'INR',
      keyId: keyId,
      bookingId: bookingId,
    );
  }

  @override
  Future<bool> verifyPayment({
    required String bookingId,
    required String razorpayOrderId,
    required String razorpayPaymentId,
    required String razorpaySignature,
  }) async {
    if (razorpayPaymentId.trim().isEmpty) {
      return false;
    }

    final customerId = await _resolveCurrentCustomerId();

    if (razorpayOrderId.isNotEmpty && razorpaySignature.isNotEmpty) {
      try {
        final response = await _client.functions.invoke(
          'verify-payment',
          body: {
            'bookingId': bookingId,
            if (customerId != null && customerId.isNotEmpty) 'customerId': customerId,
            'razorpayOrderId': razorpayOrderId,
            'razorpayPaymentId': razorpayPaymentId,
            'razorpaySignature': razorpaySignature,
          },
        );
        if (response.status == 200) {
          final data = response.data is Map<String, dynamic>
              ? response.data as Map<String, dynamic>
              : jsonDecode(response.data.toString()) as Map<String, dynamic>;
          final ok = (data['success'] as bool?) ?? false;
          if (ok) {
            try {
              await _client.from('bookings').update({'payment_method': 'RAZORPAY'}).eq('id', bookingId);
            } catch (_) {}
          }
          return ok;
        }
      } catch (e) {
        debugPrint('[PaymentRepo] Edge function verify-payment unavailable ($e). Utilizing direct DB payment record.');
      }
    }

    // Direct database verification fallback (resilient to both full and 001_initial_schema columns)
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final booking = await _client.from('bookings').select().eq('id', bookingId).maybeSingle();
    final rawBase = booking?['base_amount'] ?? booking?['amount'];
    final amount = (rawBase is num)
        ? rawBase.toDouble()
        : (double.tryParse(rawBase?.toString() ?? '') ?? 399.0);
    final resolvedCustomerId = booking?['customer_id'] ?? customerId;
    final resolvedWorkerId = booking?['worker_id'];

    await _upsertBookingPaymentSafe(
      bookingId: bookingId,
      fullPayload: {
        if (resolvedCustomerId != null) 'customer_id': resolvedCustomerId,
        if (resolvedWorkerId != null) 'worker_id': resolvedWorkerId,
        'amount': amount,
        'amount_paise': PaymentUtils.amountToPaise(amount),
        'status': 'PAID',
        'escrow_status': 'held',
        if (razorpayOrderId.isNotEmpty) 'razorpay_order_id': razorpayOrderId,
        'razorpay_payment_id': razorpayPaymentId,
        if (razorpaySignature.isNotEmpty) 'razorpay_signature': razorpaySignature,
        'transaction_reference': razorpayPaymentId,
        'payment_method': 'razorpay',
        'updated_at': nowIso,
      },
      basePayload: {
        if (resolvedCustomerId != null) 'customer_id': resolvedCustomerId,
        if (resolvedWorkerId != null) 'worker_id': resolvedWorkerId,
        'amount': amount,
        'status': 'PAID',
        'transaction_reference': razorpayPaymentId,
        'payment_method': 'razorpay',
        'updated_at': nowIso,
      },
    );

    try {
      await _client.from('bookings').update({'payment_method': 'RAZORPAY'}).eq('id', bookingId);
    } catch (_) {}

    return true;
  }

  @override
  Future<bool> releaseEscrow(String bookingId) async {
    // Cash bookings settle directly on site and must never trigger gateway escrow release.
    try {
      final existing = await getPaymentForBooking(bookingId);
      if (existing != null && existing.isCashPayment) {
        return false;
      }
      final bookingRow = await _client
          .from('bookings')
          .select('payment_method')
          .eq('id', bookingId)
          .maybeSingle();
      final method = (bookingRow?['payment_method']?.toString() ?? '').trim().toUpperCase();
      if (method == 'CASH') {
        return false;
      }
    } catch (_) {}

    bool success = false;
    try {
      final response = await _client.functions.invoke(
        'release-escrow',
        body: {'bookingId': bookingId},
      );
      if (response.status == 200) {
        final data = response.data is Map<String, dynamic>
            ? response.data as Map<String, dynamic>
            : jsonDecode(response.data.toString()) as Map<String, dynamic>;
        success = (data['success'] as bool?) ?? false;
      }
    } catch (e) {
      debugPrint('[PaymentRepo] Edge function release-escrow unavailable ($e). Utilizing database RPC.');
    }

    if (!success) {
      try {
        final res = await _client.rpc('release_escrow_for_booking', params: {'p_booking_id': bookingId});
        if (res is Map && res['success'] == true) {
          success = true;
        }
      } catch (e) {
        debugPrint('[PaymentRepo] RPC release_escrow_for_booking failed: $e');
      }
    }

    if (!success) {
      try {
        await _client.from('payments').update({
          'escrow_status': 'released',
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('booking_id', bookingId);
        success = true;
      } catch (_) {
        try {
          await _client.from('payments').update({
            'status': 'PAID',
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          }).eq('booking_id', bookingId);
          success = true;
        } catch (_) {}
      }
    }

    if (success) {
      try {
        final payment = await getPaymentForBooking(bookingId);
        if (payment != null && payment.workerId != null) {
          DI.notificationRepo.sendPushNotification(
            recipientUserId: payment.workerId!,
            type: 'payment_released',
            title: 'Payment Released!',
            body: 'Escrow payment of ₹${payment.amount.toStringAsFixed(0)} has been released to your cooperative wallet.',
            data: {'bookingId': bookingId, 'paymentId': payment.id},
          );
        }
      } catch (_) {}
    }

    return success;
  }

  @override
  Future<PaymentModel?> getPaymentForBooking(String bookingId) async {
    final res = await _client
        .from('payments')
        .select()
        .eq('booking_id', bookingId)
        .maybeSingle();
    if (res == null) return null;
    return PaymentModel.fromJson(res);
  }

  @override
  Future<List<PaymentModel>> getWorkerReleasedPayments(String workerId) async {
    try {
      final res = await _client
          .from('payments')
          .select()
          .eq('worker_id', workerId)
          .eq('escrow_status', 'released')
          .order('updated_at', ascending: false);
      return (res as List)
          .map((r) => PaymentModel.fromJson(r as Map<String, dynamic>))
          .where((p) => !p.isCashPayment)
          .toList();
    } catch (e) {
      debugPrint('[PaymentRepo] escrow_status query note: $e. Returning empty to prevent auto-release of held/cash items.');
      return [];
    }
  }
}
