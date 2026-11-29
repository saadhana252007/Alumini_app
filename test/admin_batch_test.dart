import 'package:flutter_test/flutter_test.dart';
import 'package:alumini_app/core/constants.dart';
import 'package:alumini_app/data/models/booking.dart';

void main() {
  group('Admin Request Details & Sections Mapping', () {
    test('BookingRequest model correctly represents EDC vs SAH facility', () {
      final edcBooking = BookingRequest(
        id: 'r-1',
        reference: 'EDC-ALM-101',
        visitorName: 'Rajesh Kumar',
        address: 'Dhanbad',
        nationality: 'indian',
        mobile: '9876543210',
        purpose: 'official',
        personsLodging: 1,
        personsFood: 0,
        childrenUnder12: 0,
        guestDetails: const [],
        numRooms: 1,
        category: 'C',
        subCategory: '',
        roomType: 'standard',
        arrivalAt: DateTime(2026, 12, 1),
        departureAt: DateTime(2026, 12, 3),
        lodgingBilledTo: 'visitor',
        foodBilledTo: 'visitor',
        isStudentGuest: false,
        forwardedByDsw: false,
        extendedStayApproved: false,
        indenterName: 'Rajesh Kumar',
        status: RequestStatus.submitted,
        currentStage: 1,
        createdAt: DateTime(2026, 11, 29),
        facilityType: 'edc',
      );

      expect(edcBooking.isSah, isFalse);
      expect(edcBooking.facilityName, 'Executive Development Centre (EDC)');

      final sahBooking = BookingRequest(
        id: 'r-2',
        reference: 'SAH-ALM-202',
        visitorName: 'Dr. Anita Roy',
        address: 'Ranchi',
        nationality: 'indian',
        mobile: '9812345678',
        purpose: 'personal',
        personsLodging: 2,
        personsFood: 2,
        childrenUnder12: 0,
        guestDetails: const [],
        numRooms: 1,
        category: 'C',
        subCategory: '',
        roomType: 'suite',
        arrivalAt: DateTime(2026, 12, 5),
        departureAt: DateTime(2026, 12, 7),
        lodgingBilledTo: 'visitor',
        foodBilledTo: 'visitor',
        isStudentGuest: false,
        forwardedByDsw: false,
        extendedStayApproved: false,
        indenterName: 'Dr. Anita Roy',
        status: RequestStatus.approved,
        currentStage: 2,
        createdAt: DateTime(2026, 11, 29),
        facilityType: 'sah',
      );

      expect(sahBooking.isSah, isTrue);
      expect(sahBooking.facilityName, 'Senior Academic Hostel (SAH)');
    });
  });
}
