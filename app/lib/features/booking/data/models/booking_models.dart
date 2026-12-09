export '../../../../core/models/booking_status.dart';
import '../../../customer/data/models/customer_models.dart';
import '../../../../core/models/booking_status.dart';

class Booking {
  final String id;
  final String customerId;
  final String workerId;
  final String serviceId;
  final String serviceName;
  final String workerName;
  final String scheduledDate;
  final String scheduledTime;
  final String address;
  final double amount;
  final BookingStatus status;
  final String bookingType;

  Booking({
    required this.id,
    required this.customerId,
    required this.workerId,
    required this.serviceId,
    required this.serviceName,
    required this.workerName,
    required this.scheduledDate,
    required this.scheduledTime,
    required this.address,
    required this.amount,
    this.status = BookingStatus.pending,
    this.bookingType = 'NORMAL',
  });
}

class BookingFlowState {
  ServiceCategory? selectedCategory;
  Worker? selectedWorker;
  String? selectedServiceName;
  double? selectedServiceRate;
  String? pricingExplanation;
  String? selectedDate;
  String? selectedTime;
  String? address;
  String? addressId;
  double? latitude;
  double? longitude;
  bool isEmergency;
  String bookingType;

  BookingFlowState({
    this.selectedCategory,
    this.selectedWorker,
    this.selectedServiceName,
    this.selectedServiceRate,
    this.pricingExplanation,
    this.selectedDate,
    this.selectedTime,
    this.address,
    this.addressId,
    this.latitude,
    this.longitude,
    this.isEmergency = false,
    this.bookingType = 'NORMAL',
  });
}

// Global mutable state for demo purposes (to pass between screens easily without Provider)
final bookingFlowState = BookingFlowState();

