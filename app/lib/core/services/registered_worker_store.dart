import '../../features/customer/data/models/customer_models.dart';

/// In-memory store of real registered workers across the app lifecycle.
/// Retains actual artisan names, trades, and details so customer discovery
/// never displays dummy placeholder text like 'Verified Union Artisan'.
class RegisteredWorkerStore {
  static final Map<String, String> names = {};
  static final Map<String, String> trades = {};
  static final Map<String, String> phones = {};
  static final Map<String, Worker> workers = {};
  static final Set<String> _approvedWorkerIds = {
    '19b8e615-d600-4945-8ecf-173a6e6d079e',
    'ambekar-devesh-pune-uid',
  };

  static void setApproved(String workerId, bool approved) {
    if (approved) {
      _approvedWorkerIds.add(workerId);
    } else {
      _approvedWorkerIds.remove(workerId);
    }
  }

  static bool isApproved(String workerId) {
    return _approvedWorkerIds.contains(workerId);
  }

  static void registerWorker({
    required String workerId,
    required String fullName,
    required String trade,
    String? phone,
    Worker? workerModel,
    bool isApproved = false,
  }) {
    final cleanName = fullName.trim();
    if (cleanName.isNotEmpty && !cleanName.startsWith('User ') && !cleanName.startsWith('Artisan (')) {
      names[workerId] = cleanName;
    }
    if (trade.trim().isNotEmpty) {
      trades[workerId] = trade.trim();
    }
    if (phone != null && phone.trim().isNotEmpty) {
      phones[workerId] = phone.trim();
    }
    if (isApproved) {
      _approvedWorkerIds.add(workerId);
    }
    if (workerModel != null) {
      workers[workerId] = workerModel;
    }
  }

  static String? getName(String workerId) => names[workerId];
  static String? getTrade(String workerId) => trades[workerId];
  static String? getPhone(String workerId) => phones[workerId];
  static List<Worker> getRegisteredWorkers() => workers.values.toList();
}
