import 'package:flutter_test/flutter_test.dart';

String? validateAdminEmail(String? value) {
  final val = value?.trim().toLowerCase() ?? '';
  if (val.isEmpty || !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(val)) {
    return 'Please enter a valid email ID';
  }
  return null;
}

void main() {
  group('Admin Login Email ID validation', () {
    test('rejects empty or null email', () {
      expect(validateAdminEmail(null), 'Please enter a valid email ID');
      expect(validateAdminEmail(''), 'Please enter a valid email ID');
      expect(validateAdminEmail('   '), 'Please enter a valid email ID');
    });

    test('rejects malformed email format', () {
      expect(validateAdminEmail('plainaddress'), 'Please enter a valid email ID');
      expect(validateAdminEmail('@missinguser.com'), 'Please enter a valid email ID');
      expect(validateAdminEmail('user@.com'), 'Please enter a valid email ID');
      expect(validateAdminEmail('user@domain'), 'Please enter a valid email ID');
    });

    test('accepts any valid email domain (not restricted to iitism.ac.in)', () {
      expect(validateAdminEmail('admin.user@gmail.com'), isNull);
      expect(validateAdminEmail('dean.hostel@yahoo.com'), isNull);
      expect(validateAdminEmail('edc.super@outlook.com'), isNull);
      expect(validateAdminEmail('admin@custom-corp.org'), isNull);
      expect(validateAdminEmail('official@iitism.ac.in'), isNull);
    });

    test('trims and lowercases input cleanly', () {
      expect(validateAdminEmail('   Admin.Official@Gmail.COM   '), isNull);
    });
  });
}
