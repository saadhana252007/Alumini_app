import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alumini_app/data/models/booking.dart';
import 'package:alumini_app/data/models/profile.dart';
import 'package:alumini_app/viewmodels/admin_viewmodel.dart';
import 'package:alumini_app/views/admin/alumni_verification_view.dart';

void main() {
  group('AlumniVerificationItem & AlumniClaimItem mapping', () {
    test('Maps complete registration fields including course, branch, retired & pincode', () {
      final item = AlumniVerificationItem.fromMap({
        'id': 'u-1',
        'full_name': 'Saadhana Kumari',
        'email': 'saa@gmail.com',
        'admission_no': '25JESAA',
        'contact_no': '+911234567890',
        'whatsapp_no': '+919876543210',
        'alt_email': 'alt@gmail.com',
        'alt_phone': '+919988776655',
        'course_name': 'Bachelor of Technology (B.Tech)',
        'branch_name': 'Computer Science & Engineering',
        'batch_year': 2024,
        'current_position': 'Software Engineer',
        'organisation': 'Tech Corp',
        'address_line': '12 MG Road',
        'city': 'Dhanbad',
        'state': 'Jharkhand',
        'country': 'India',
        'pincode': '826004',
        'verification_status': 'pending',
        'is_retired': false,
        'created_at': '2026-12-01T10:00:00Z',
      });

      expect(item.displayCourse, 'Bachelor of Technology (B.Tech)');
      expect(item.displayBranch, 'Computer Science & Engineering');
      expect(item.displayDesignation, 'Software Engineer');
      expect(item.displayOrganisation, 'Tech Corp');
      expect(item.displayAddress, '12 MG Road, Dhanbad, Jharkhand, India - 826004');
      expect(item.altEmail, 'alt@gmail.com');
      expect(item.altPhone, '+919988776655');
      expect(item.verificationStatus, 'pending');
    });

    test('Parses flat admission_number_claims fields accurately', () {
      final claim = AlumniClaimItem.fromMap({
        'id': 'c-1',
        'admission_no': '19JE0001',
        'existing_profile_id': 'p-1',
        'claimant_name': 'Ravi Verma',
        'claimant_email': 'ravi@gmail.com',
        'claimant_phone': '+919876543210',
        'claimant_remarks': 'Graduated in 2023 CSE',
        'status': 'pending',
        'created_at': '2026-12-01T10:00:00Z',
      });

      expect(claim.admissionNo, '19JE0001');
      expect(claim.claimantDetails['claimant_name'], 'Ravi Verma');
      expect(claim.claimantDetails['claimant_email'], 'ravi@gmail.com');
      expect(claim.claimantDetails['claimant_contact'], '+919876543210');
      expect(claim.claimantDetails['notes'], 'Graduated in 2023 CSE');
      expect(claim.status, 'pending');
    });

    test('AuditEntry renders alumni verification descriptions clearly', () {
      final entry = AuditEntry.fromMap({
        'action': 'alumni.verification',
        'entity_type': 'profiles',
        'details': {'full_name': 'Saadhana', 'status': 'verified'},
        'created_at': '2026-12-01T10:00:00Z',
      });

      expect(entry.description, 'Saadhana verification marked verified');
    });
  });

  group('AlumniVerificationView widget tests', () {
    testWidgets('Shows pending, duplicate, claim counts and complete alumnus details',
        (tester) async {
      final pendingAlumni = AlumniVerificationItem(
        id: 'a-1',
        fullName: 'Saadhana Verma',
        email: 'saadhana@gmail.com',
        admissionNo: '25JESAA',
        contactNo: '+919876543210',
        whatsappNo: '+919876543210',
        courseName: 'Bachelor of Technology (B.Tech)',
        branchName: 'Computer Science & Engineering',
        batchYear: 2024,
        currentPosition: 'Senior Analyst',
        organisation: 'ABC Ltd',
        addressLine: '42 Park Street',
        city: 'Kolkata',
        state: 'West Bengal',
        country: 'India',
        pincode: '700016',
        verificationStatus: 'pending',
        createdAt: DateTime(2026, 12, 1),
      );

      final verifiedAlumni = AlumniVerificationItem(
        id: 'a-2',
        fullName: 'Senior Alumnus',
        email: 'senior@gmail.com',
        admissionNo: '80MIN01',
        courseName: 'Bachelor of Technology (B.Tech)',
        branchName: 'Mining Engineering',
        batchYear: 1984,
        isRetired: true,
        retirementYear: 2020,
        previousPosition: 'Chief Engineer',
        previousOrganisation: 'Coal India',
        verificationStatus: 'verified',
        createdAt: DateTime(2026, 11, 20),
      );

      final claim = AlumniClaimItem(
        id: 'c-1',
        admissionNo: '25JESAA',
        existingProfileId: 'a-1',
        claimantDetails: const {
          'claimant_name': 'Claimant Test',
          'claimant_email': 'claim@gmail.com',
          'claimant_contact': '9999988888',
          'notes': 'Original roll no',
        },
        status: 'pending',
        createdAt: DateTime(2026, 12, 1),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            allAlumniVerificationsProvider.overrideWith(
              (ref) async => [pendingAlumni, verifiedAlumni],
            ),
            alumniClaimsProvider.overrideWith((ref) async => [claim]),
          ],
          child: const MaterialApp(
            home: Scaffold(body: AlumniVerificationView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Counts on filter chips
      expect(find.text('Pending Verification (1)'), findsOneWidget);
      expect(find.text('Admission Claims (1)'), findsOneWidget);
      expect(find.text('Verified Alumni (1)'), findsOneWidget);
      expect(find.text('All Profiles (2)'), findsOneWidget);

      // Pending card shows full details (course, branch, address, pincode)
      expect(find.text('Saadhana Verma'), findsOneWidget);
      expect(
        find.text(
            'Bachelor of Technology (B.Tech) • Computer Science & Engineering'),
        findsOneWidget,
      );
      expect(find.textContaining('42 Park Street, Kolkata'), findsOneWidget);
      expect(find.textContaining('700016'), findsOneWidget);
      expect(find.text('Verify Alumnus'), findsOneWidget);

      // Switch to Admission Claims chip
      await tester.tap(find.text('Admission Claims (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Claim for Admission No: 25JESAA'), findsOneWidget);
      expect(find.text('Claimant Test'), findsOneWidget);

      // Switch to Verified Alumni chip and verify retired display
      await tester.tap(find.text('Verified Alumni (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Senior Alumnus'), findsOneWidget);
      expect(find.text('RETIRED (2020)'), findsOneWidget);
    });
  });
}
