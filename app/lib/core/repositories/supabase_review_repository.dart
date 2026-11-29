import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'i_review_repository.dart';
import '../models/review_models.dart';
import '../config/dependency_injection.dart';

class SupabaseReviewRepository implements IReviewRepository {
  final SupabaseClient _client;

  SupabaseReviewRepository(this._client);

  Future<Map<String, dynamic>> _fetchReviewRowSafe(String reviewId) async {
    try {
      final row = await _client
          .from('reviews')
          .select('''
            id, booking_id, customer_id, worker_id, rating, comment, created_at, updated_at,
            users!customer_id(full_name, avatar_url)
          ''')
          .eq('id', reviewId)
          .single();
      return Map<String, dynamic>.from(row);
    } catch (_) {
      try {
        final row = await _client
            .from('reviews')
            .select('id, booking_id, customer_id, worker_id, rating, comment, created_at')
            .eq('id', reviewId)
            .single();
        return Map<String, dynamic>.from(row);
      } catch (e) {
        rethrow;
      }
    }
  }

  Future<void> _syncWorkerRatingInDb(String workerId) async {
    try {
      final reviews = await _client
          .from('reviews')
          .select('rating')
          .eq('worker_id', workerId);
      final list = (reviews as List);
      if (list.isEmpty) return;

      final count = list.length;
      final sum = list.fold<int>(0, (prev, r) => prev + ((r['rating'] as num?)?.toInt() ?? 0));
      final avg = double.parse((sum / count).toStringAsFixed(2));

      try {
        await _client.from('workers').update({
          'rating': avg,
          'review_count': count,
        }).eq('id', workerId);
      } catch (_) {
        // Fallback if review_count column does not exist on workers table
        await _client.from('workers').update({
          'rating': avg,
        }).eq('id', workerId);
      }
    } catch (e) {
      debugPrint('[SupabaseReviewRepo] Worker rating sync note: $e');
    }
  }

  @override
  Future<ReviewModel> submitReview({
    required String bookingId,
    required int rating,
    String? comment,
  }) async {
    String? reviewId;
    String? resolvedWorkerId;
    final cleanComment = (comment != null && comment.trim().isNotEmpty) ? comment.trim() : null;

    // 1. Try authoritative RPC first (works cleanly when Supabase Auth uid matches booking)
    try {
      final response = await _client.rpc('submit_booking_review', params: {
        'p_booking_id': bookingId,
        'p_rating': rating,
        'p_comment': cleanComment,
      });

      final Map<String, dynamic> data;
      if (response is Map<String, dynamic>) {
        data = response;
      } else if (response is Map) {
        data = Map<String, dynamic>.from(response);
      } else if (response is String) {
        data = jsonDecode(response) as Map<String, dynamic>;
      } else {
        data = {};
      }

      if (data['success'] == true && data['review_id'] != null) {
        reviewId = data['review_id'].toString();
        resolvedWorkerId = data['worker_id']?.toString();
      } else {
        debugPrint('[SupabaseReviewRepo] RPC submit_booking_review returned: $data — falling back to direct table write');
      }
    } catch (e) {
      debugPrint('[SupabaseReviewRepo] RPC submit_booking_review exception: $e — falling back to direct table write');
    }

    // 2. Resilient direct write fallback (essential for Firebase Phone Auth bridged users where auth.uid() is null/different)
    if (reviewId == null) {
      final bookingRow = await _client
          .from('bookings')
          .select('id, customer_id, worker_id, status')
          .eq('id', bookingId)
          .maybeSingle();

      if (bookingRow == null) {
        throw Exception('Booking record not found in database.');
      }

      final bookingStatus = (bookingRow['status']?.toString() ?? '').toLowerCase();
      if (bookingStatus != 'completed') {
        throw Exception('Only completed bookings can be reviewed (current status: $bookingStatus).');
      }

      final customerId = bookingRow['customer_id']?.toString();
      final workerId = bookingRow['worker_id']?.toString();
      if (customerId == null || customerId.isEmpty || workerId == null || workerId.isEmpty) {
        throw Exception('Booking is missing customer or artisan assignment.');
      }
      resolvedWorkerId = workerId;

      final existing = await _client
          .from('reviews')
          .select('id')
          .eq('booking_id', bookingId)
          .maybeSingle();

      if (existing != null && existing['id'] != null) {
        final existingId = existing['id'].toString();
        try {
          await _client.from('reviews').update({
            'rating': rating,
            'comment': cleanComment,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          }).eq('id', existingId);
        } catch (_) {
          await _client.from('reviews').update({
            'rating': rating,
            'comment': cleanComment,
          }).eq('id', existingId);
        }
        reviewId = existingId;
      } else {
        try {
          final inserted = await _client.from('reviews').insert({
            'booking_id': bookingId,
            'customer_id': customerId,
            'worker_id': workerId,
            'rating': rating,
            'comment': cleanComment,
          }).select('id').single();
          reviewId = inserted['id'].toString();
        } catch (insertErr) {
          // Handle race/duplicate booking_id safely
          final retryExisting = await _client
              .from('reviews')
              .select('id')
              .eq('booking_id', bookingId)
              .maybeSingle();
          if (retryExisting != null && retryExisting['id'] != null) {
            final existingId = retryExisting['id'].toString();
            await _client.from('reviews').update({
              'rating': rating,
              'comment': cleanComment,
            }).eq('id', existingId);
            reviewId = existingId;
          } else {
            rethrow;
          }
        }
      }
    }

    // 3. Ensure worker rating & count are synchronized in workers table
    if (resolvedWorkerId != null && resolvedWorkerId.isNotEmpty) {
      await _syncWorkerRatingInDb(resolvedWorkerId);
    }

    // 4. Fetch full review model safely
    final row = await _fetchReviewRowSafe(reviewId);
    final model = ReviewModel.fromJson(row);

    try {
      DI.notificationRepo.sendPushNotification(
        recipientUserId: model.workerId,
        type: 'review_received',
        title: 'New Rating & Review Received',
        body: 'A customer gave you a $rating-star rating for their booking.',
        data: {
          'bookingId': bookingId,
          'reviewId': reviewId,
        },
      );
    } catch (_) {}

    return model;
  }

  @override
  Future<ReviewModel?> getReviewForBooking(String bookingId) async {
    try {
      final row = await _client
          .from('reviews')
          .select('''
            id, booking_id, customer_id, worker_id, rating, comment, created_at, updated_at,
            users!customer_id(full_name, avatar_url)
          ''')
          .eq('booking_id', bookingId)
          .maybeSingle();

      if (row == null) return null;
      return ReviewModel.fromJson(Map<String, dynamic>.from(row));
    } catch (_) {
      final row = await _client
          .from('reviews')
          .select('id, booking_id, customer_id, worker_id, rating, comment, created_at')
          .eq('booking_id', bookingId)
          .maybeSingle();
      if (row == null) return null;
      return ReviewModel.fromJson(Map<String, dynamic>.from(row));
    }
  }

  @override
  Future<List<ReviewModel>> getWorkerReviews(String workerId, {int limit = 20, int offset = 0}) async {
    try {
      final response = await _client
          .from('reviews')
          .select('''
            id, booking_id, customer_id, worker_id, rating, comment, created_at, updated_at,
            users!customer_id(full_name, avatar_url)
          ''')
          .eq('worker_id', workerId)
          .order('created_at', ascending: false)
          .range(offset, offset + limit - 1);

      return (response as List).map((r) => ReviewModel.fromJson(Map<String, dynamic>.from(r as Map))).toList();
    } catch (_) {
      final response = await _client
          .from('reviews')
          .select('id, booking_id, customer_id, worker_id, rating, comment, created_at')
          .eq('worker_id', workerId)
          .order('created_at', ascending: false)
          .range(offset, offset + limit - 1);

      return (response as List).map((r) => ReviewModel.fromJson(Map<String, dynamic>.from(r as Map))).toList();
    }
  }

  @override
  Future<WorkerRatingSummary> getWorkerRatingSummary(String workerId) async {
    try {
      final response = await _client.rpc('get_worker_rating_summary', params: {
        'p_worker_id': workerId,
      });

      final Map<String, dynamic> data;
      if (response is Map<String, dynamic>) {
        data = response;
      } else if (response is Map) {
        data = Map<String, dynamic>.from(response);
      } else if (response is String) {
        data = jsonDecode(response) as Map<String, dynamic>;
      } else {
        data = {};
      }

      return WorkerRatingSummary.fromJson(data);
    } catch (_) {
      final reviews = await _client
          .from('reviews')
          .select('rating')
          .eq('worker_id', workerId);

      if ((reviews as List).isEmpty) {
        return WorkerRatingSummary(workerId: workerId, averageRating: 0.0, reviewCount: 0);
      }

      final count = reviews.length;
      final sum = reviews.fold<int>(0, (prev, r) => prev + ((r['rating'] as num?)?.toInt() ?? 0));
      final avg = count > 0 ? (sum / count) : 0.0;

      return WorkerRatingSummary(
        workerId: workerId,
        averageRating: double.parse(avg.toStringAsFixed(2)),
        reviewCount: count,
      );
    }
  }

  @override
  Future<List<ReviewModel>> getAllReviews({int limit = 50, int offset = 0}) async {
    try {
      final response = await _client
          .from('reviews')
          .select('''
            id, booking_id, customer_id, worker_id, rating, comment, created_at, updated_at,
            users!customer_id(full_name, avatar_url)
          ''')
          .order('created_at', ascending: false)
          .range(offset, offset + limit - 1);

      return (response as List).map((r) => ReviewModel.fromJson(Map<String, dynamic>.from(r as Map))).toList();
    } catch (_) {
      final response = await _client
          .from('reviews')
          .select('id, booking_id, customer_id, worker_id, rating, comment, created_at')
          .order('created_at', ascending: false)
          .range(offset, offset + limit - 1);

      return (response as List).map((r) => ReviewModel.fromJson(Map<String, dynamic>.from(r as Map))).toList();
    }
  }

  @override
  Future<bool> deleteReview(String reviewId) async {
    await _client.from('reviews').delete().eq('id', reviewId);
    return true;
  }
}
