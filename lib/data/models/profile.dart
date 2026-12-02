enum AdminRole {
  edcAdmin('edc_admin', 'EDC Admin'),
  dean('dean_admin', 'Dean Admin'),
  superAdmin('super_admin', 'Super Admin'),
  alumni('alumni', 'Alumnus');

  const AdminRole(this.db, this.label);
  final String db;
  final String label;

  static AdminRole fromDb(String v) =>
      values.firstWhere((r) => r.db == v, orElse: () => AdminRole.alumni);
}

class Profile {
  const Profile({
    required this.id,
    required this.fullName,
    required this.email,
    required this.role,
    required this.isActive,
    this.verificationStatus,
  });

  final String id;
  final String fullName;
  final String email;
  final AdminRole role;
  final bool isActive;
  final String? verificationStatus;

  factory Profile.fromMap(Map<String, dynamic> m) => Profile(
        id: (m['id'] ?? '').toString(),
        fullName: (m['full_name'] ?? '').toString(),
        email: (m['email'] ?? '').toString(),
        role: AdminRole.fromDb((m['role'] ?? 'edc_admin').toString()),
        isActive: m['is_active'] as bool? ?? false,
        verificationStatus: m['verification_status'] as String?,
      );
}

class AlumniVerificationItem {
  final String id;
  final String fullName;
  final String email;
  final String? admissionNo;
  final String? contactNo;
  final String? whatsappNo;
  final String? altEmail;
  final String? altPhone;
  final String? departmentName;
  final String? courseId;
  final String? courseName;
  final String? courseCustom;
  final String? branchId;
  final String? branchName;
  final String? branchCustom;
  final String? branchYearsOffered;
  final String? branchReviewStatus;
  final int? batchYear;
  final String? currentPosition;
  final String? organisation;
  final bool isRetired;
  final int? retirementYear;
  final String? previousPosition;
  final String? previousOrganisation;
  final String? addressLine;
  final String? city;
  final String? state;
  final String? country;
  final String? pincode;
  final String verificationStatus; // 'pending', 'verified', 'rejected'
  final bool isActive;
  final String? photoUrl;
  final DateTime createdAt;
  final String? possibleDuplicateOf;
  final String? duplicateReviewStatus;
  final String? matchedProfileName;
  final String? matchedProfileEmail;
  final String? matchedProfileAdmissionNo;
  final String? emailNormalized;
  final String? contactE164;
  final String? admissionNoNormalized;

  const AlumniVerificationItem({
    required this.id,
    required this.fullName,
    required this.email,
    this.admissionNo,
    this.contactNo,
    this.whatsappNo,
    this.altEmail,
    this.altPhone,
    this.departmentName,
    this.courseId,
    this.courseName,
    this.courseCustom,
    this.branchId,
    this.branchName,
    this.branchCustom,
    this.branchYearsOffered,
    this.branchReviewStatus,
    this.batchYear,
    this.currentPosition,
    this.organisation,
    this.isRetired = false,
    this.retirementYear,
    this.previousPosition,
    this.previousOrganisation,
    this.addressLine,
    this.city,
    this.state,
    this.country,
    this.pincode,
    required this.verificationStatus,
    this.isActive = true,
    this.photoUrl,
    required this.createdAt,
    this.possibleDuplicateOf,
    this.duplicateReviewStatus,
    this.matchedProfileName,
    this.matchedProfileEmail,
    this.matchedProfileAdmissionNo,
    this.emailNormalized,
    this.contactE164,
    this.admissionNoNormalized,
  });

  String get displayCourse {
    if (courseCustom != null && courseCustom!.trim().isNotEmpty) {
      return '${courseCustom!.trim()} (Other)';
    }
    if (courseName != null && courseName!.trim().isNotEmpty) {
      return courseName!.trim();
    }
    return 'Not specified';
  }

  String get displayBranch {
    if (branchCustom != null && branchCustom!.trim().isNotEmpty) {
      final yrs = (branchYearsOffered != null && branchYearsOffered!.trim().isNotEmpty)
          ? ' (${branchYearsOffered!.trim()})'
          : '';
      return '${branchCustom!.trim()}$yrs [Custom]';
    }
    if (branchName != null && branchName!.trim().isNotEmpty) {
      return branchName!.trim();
    }
    if (departmentName != null && departmentName!.trim().isNotEmpty) {
      return departmentName!.trim();
    }
    return 'Not specified';
  }

  String get displayDesignation {
    final pos = currentPosition?.trim();
    if (pos != null && pos.isNotEmpty) return pos;
    final prev = previousPosition?.trim();
    if (prev != null && prev.isNotEmpty) return prev;
    return '-';
  }

  String get displayOrganisation {
    final org = organisation?.trim();
    if (org != null && org.isNotEmpty) return org;
    final prev = previousOrganisation?.trim();
    if (prev != null && prev.isNotEmpty) return prev;
    return '-';
  }

  String get displayAddress {
    final parts = <String>[
      if (addressLine != null && addressLine!.trim().isNotEmpty) addressLine!.trim(),
      if (city != null && city!.trim().isNotEmpty) city!.trim(),
      if (state != null && state!.trim().isNotEmpty) state!.trim(),
      if (country != null && country!.trim().isNotEmpty) country!.trim(),
    ];
    final joined = parts.isEmpty ? '-' : parts.join(', ');
    if (pincode != null && pincode!.trim().isNotEmpty) {
      return '$joined - ${pincode!.trim()}';
    }
    return joined;
  }

  AlumniVerificationItem copyWith({
    String? courseName,
    String? branchName,
    String? departmentName,
    String? matchedProfileName,
    String? matchedProfileEmail,
    String? matchedProfileAdmissionNo,
  }) {
    return AlumniVerificationItem(
      id: id,
      fullName: fullName,
      email: email,
      admissionNo: admissionNo,
      contactNo: contactNo,
      whatsappNo: whatsappNo,
      altEmail: altEmail,
      altPhone: altPhone,
      departmentName: departmentName ?? this.departmentName,
      courseId: courseId,
      courseName: courseName ?? this.courseName,
      courseCustom: courseCustom,
      branchId: branchId,
      branchName: branchName ?? this.branchName,
      branchCustom: branchCustom,
      branchYearsOffered: branchYearsOffered,
      branchReviewStatus: branchReviewStatus,
      batchYear: batchYear,
      currentPosition: currentPosition,
      organisation: organisation,
      isRetired: isRetired,
      retirementYear: retirementYear,
      previousPosition: previousPosition,
      previousOrganisation: previousOrganisation,
      addressLine: addressLine,
      city: city,
      state: state,
      country: country,
      pincode: pincode,
      verificationStatus: verificationStatus,
      isActive: isActive,
      photoUrl: photoUrl,
      createdAt: createdAt,
      possibleDuplicateOf: possibleDuplicateOf,
      duplicateReviewStatus: duplicateReviewStatus,
      matchedProfileName: matchedProfileName ?? this.matchedProfileName,
      matchedProfileEmail: matchedProfileEmail ?? this.matchedProfileEmail,
      matchedProfileAdmissionNo:
          matchedProfileAdmissionNo ?? this.matchedProfileAdmissionNo,
      emailNormalized: emailNormalized,
      contactE164: contactE164,
      admissionNoNormalized: admissionNoNormalized,
    );
  }

  factory AlumniVerificationItem.fromMap(Map<String, dynamic> m) =>
      AlumniVerificationItem(
        id: (m['id'] ?? '').toString(),
        fullName: (m['full_name'] ?? 'Alumnus').toString(),
        email: (m['email'] ?? '').toString(),
        admissionNo: m['admission_no'] as String?,
        contactNo: (m['contact_no'] ?? m['contact_e164']) as String?,
        whatsappNo: m['whatsapp_no'] as String?,
        altEmail: (m['alt_email'] ?? m['alternate_email']) as String?,
        altPhone:
            (m['alt_phone'] ?? m['alternate_phone'] ?? m['alt_phone_e164'])
                as String?,
        departmentName: m['department_name'] as String?,
        courseId: m['course_id']?.toString(),
        courseName: (m['course_name'] ?? m['course']) as String?,
        courseCustom: m['course_custom'] as String?,
        branchId: m['branch_id']?.toString(),
        branchName: (m['branch_name'] ?? m['branch']) as String?,
        branchCustom: m['branch_custom'] as String?,
        branchYearsOffered: m['branch_years_offered'] as String?,
        branchReviewStatus: m['branch_review_status'] as String?,
        batchYear: m['batch_year'] is int
            ? m['batch_year'] as int
            : int.tryParse(m['batch_year']?.toString() ?? ''),
        currentPosition: m['current_position'] as String?,
        organisation: m['organisation'] as String?,
        isRetired: m['is_retired'] as bool? ?? false,
        retirementYear: m['retirement_year'] is int
            ? m['retirement_year'] as int
            : int.tryParse(m['retirement_year']?.toString() ?? ''),
        previousPosition:
            (m['previous_designation'] ?? m['previous_position']) as String?,
        previousOrganisation: m['previous_organisation'] as String?,
        addressLine: (m['address_line'] ?? m['address']) as String?,
        city: m['city'] as String?,
        state: m['state'] as String?,
        country: m['country'] as String? ?? 'India',
        pincode: (m['pincode'] ?? m['pin'] ?? m['postal_code']) as String?,
        verificationStatus:
            (m['verification_status'] ?? 'pending').toString().toLowerCase(),
        isActive: m['is_active'] as bool? ?? true,
        photoUrl: m['photo_url'] as String?,
        createdAt: m['created_at'] != null
            ? DateTime.tryParse(m['created_at'].toString()) ?? DateTime.now()
            : DateTime.now(),
        possibleDuplicateOf: m['possible_duplicate_of']?.toString(),
        duplicateReviewStatus: m['duplicate_review_status'] as String?,
        emailNormalized: m['email_normalized'] as String?,
        contactE164: m['contact_e164'] as String?,
        admissionNoNormalized: m['admission_no_normalized'] as String?,
      );
}

class AlumniClaimItem {
  final String id;
  final String admissionNo;
  final String existingProfileId;
  final Map<String, dynamic> claimantDetails;
  final String status;
  final String? adminNotes;
  final DateTime createdAt;

  const AlumniClaimItem({
    required this.id,
    required this.admissionNo,
    required this.existingProfileId,
    required this.claimantDetails,
    required this.status,
    this.adminNotes,
    required this.createdAt,
  });

  factory AlumniClaimItem.fromMap(Map<String, dynamic> m) {
    final nested = m['claimant_details'] is Map
        ? Map<String, dynamic>.from(m['claimant_details'] as Map)
        : <String, dynamic>{};

    final flat = <String, dynamic>{
      'claimant_name':
          m['claimant_name'] ?? nested['claimant_name'] ?? '-',
      'claimant_email':
          m['claimant_email'] ?? nested['claimant_email'] ?? '-',
      'claimant_contact':
          m['claimant_phone'] ?? nested['claimant_contact'] ?? '-',
      'notes': m['claimant_remarks'] ?? nested['notes'] ?? 'None provided',
    };

    return AlumniClaimItem(
      id: (m['id'] ?? '').toString(),
      admissionNo: (m['admission_no'] ?? '').toString(),
      existingProfileId: (m['existing_profile_id'] ?? '').toString(),
      claimantDetails: flat,
      status: (m['status'] ?? 'pending').toString().toLowerCase(),
      adminNotes: (m['admin_notes'] ?? m['claimant_remarks']) as String?,
      createdAt: m['created_at'] != null
          ? DateTime.tryParse(m['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}

/// The signed-in administrator plus the permissions of their role.
/// UI uses [can] only to hide controls - the database enforces the real rules.
class AdminSession {
  const AdminSession({required this.profile, required this.permissions});

  final Profile profile;
  final Set<String> permissions;

  bool can(String permission) => permissions.contains(permission);
}
