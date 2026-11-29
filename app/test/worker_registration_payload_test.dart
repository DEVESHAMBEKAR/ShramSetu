import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/models/federation_models.dart';
import 'package:app/features/worker/data/repositories/supabase_worker_repository.dart';

void main() {
  setUp(() {
    DI.setup();
  });

  group('Worker Registration Demographic & Location Payload Persistence', () {
    test('buildRegistrationWorkerPayload includes dob, gender, pincode, district, federation_name, and membership_id', () {
      final fed = FederationModel.defaultFederations.firstWhere(
        (f) => f.id == '11111111-0000-0000-0000-000000000001',
      );

      final payload = SupabaseWorkerRepository.buildRegistrationWorkerPayload(
        workerId: '1e7a5156-0b49-4531-a71f-e4171273d738',
        structuredBio: 'Atharva (FED-PUN-261751) • Certified Electrical artisan',
        experienceYears: 2,
        serviceLocation: 'Sinhagad Road, Pune',
        serviceAreas: ['Sinhagad Road, Pune', 'Pune'],
        targetFederation: fed,
        effectiveTrade: 'Electrical',
        effectiveSkill: 'Electrical & Home Wiring',
        membershipId: 'FED-PUN-261751',
        dob: '2001-05-14',
        gender: 'Male',
        city: 'Pune',
        district: 'Pune',
        pinCode: '411041',
        skillLevel: 'Beginner',
        federationName: fed.name,
      );

      expect(payload['dob'], equals('2001-05-14'));
      expect(payload['gender'], equals('Male'));
      expect(payload['pincode'], equals('411041'));
      expect(payload['district'], equals('Pune'));
      expect(payload['city'], equals('Pune'));
      expect(payload['state'], equals(fed.state));
      expect(payload['federation_name'], equals(fed.name));
      expect(payload['membership_id'], equals('FED-PUN-261751'));
      expect(payload['trade'], equals('Electrical'));
      expect(payload['primary_skill'], equals('Electrical & Home Wiring'));
    });

    test('buildRegistrationWorkerPayload omits blank optional fields instead of sending empty strings', () {
      final fed = FederationModel.defaultFederations.first;

      final payload = SupabaseWorkerRepository.buildRegistrationWorkerPayload(
        workerId: 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
        structuredBio: 'Artisan bio',
        experienceYears: 1,
        serviceLocation: 'Kothrud',
        serviceAreas: ['Kothrud'],
        targetFederation: fed,
        effectiveTrade: 'Plumbing',
        effectiveSkill: 'Pipe Repair',
        membershipId: 'FED-PUN-260001',
        dob: '   ',
        gender: '',
        pinCode: null,
      );

      expect(payload.containsKey('dob'), isFalse);
      expect(payload.containsKey('gender'), isFalse);
      expect(payload.containsKey('pincode'), isFalse);
      expect(payload['district'], equals(fed.district));
    });

    test('MockWorkerRepository.registerWorker retains dob, gender, address, district, and pinCode', () async {
      await DI.workerRepo.registerWorker(
        workerId: 'w_demo_reg_1',
        fullName: 'Atharva Kulkarni',
        phone: '8625032942',
        skill: 'Electrical & Home Wiring',
        experienceYears: 2,
        serviceLocation: 'Sinhagad Road, Pune',
        dob: '2001-05-14',
        gender: 'Male',
        address: 'Plot 12, Anand Nagar, Sinhagad Road',
        city: 'Pune',
        district: 'Pune',
        pinCode: '411051',
        trade: 'Electrical',
      );

      final profile = await DI.workerRepo.getWorkerProfile('w_demo_reg_1');
      expect(profile.dob, equals('2001-05-14'));
      expect(profile.gender, equals('Male'));
      expect(profile.pinCode, equals('411051'));
      expect(profile.address, equals('Plot 12, Anand Nagar, Sinhagad Road'));
      expect(profile.district, equals('Pune'));
    });
  });
}
