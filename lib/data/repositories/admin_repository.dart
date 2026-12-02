import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/booking.dart';
import '../models/profile.dart';
import '../models/tariff.dart';

class AdminRepository {
  AdminRepository(this._c);
  final SupabaseClient _c;

  Future<List<Profile>> profiles() async {
    final rows = await _c.from('profiles').select().order('full_name');
    return rows
        .where((m) => m['role'] != 'alumni')
        .map(Profile.fromMap)
        .toList();
  }

  Future<List<AlumniVerificationItem>> fetchAlumniVerifications(
      {String? status}) async {
    final rows = await _c
        .from('profiles')
        .select()
        .eq('role', 'alumni')
        .order('created_at', ascending: false);

    // Load lookup maps in parallel (safe fallback if tables empty/missing)
    final coursesMap = <String, String>{};
    final branchesMap = <String, String>{};
    final deptsMap = <String, String>{};
    try {
      final results = await Future.wait([
        _c.from('courses').select('id, name'),
        _c.from('branches').select('id, name'),
        _c.from('departments').select('id, name'),
      ]);
      for (final c in results[0]) {
        coursesMap[c['id'].toString()] = c['name'].toString();
      }
      for (final b in results[1]) {
        branchesMap[b['id'].toString()] = b['name'].toString();
      }
      for (final d in results[2]) {
        deptsMap[d['id'].toString()] = d['name'].toString();
      }
    } catch (_) {}

    final byId = <String, Map<String, dynamic>>{};
    for (final m in rows) {
      byId[(m['id'] ?? '').toString()] = m;
    }

    final allAlumni = rows.map((m) {
      var item = AlumniVerificationItem.fromMap(m);
      final resolvedCourse =
          item.courseName ?? (item.courseId != null ? coursesMap[item.courseId] : null);
      final resolvedBranch =
          item.branchName ?? (item.branchId != null ? branchesMap[item.branchId] : null);
      final deptId = m['department_id']?.toString();
      final resolvedDept =
          item.departmentName ?? (deptId != null ? deptsMap[deptId] : null);
      final matched = item.possibleDuplicateOf != null
          ? byId[item.possibleDuplicateOf!]
          : null;

      item = item.copyWith(
        courseName: resolvedCourse,
        branchName: resolvedBranch,
        departmentName: resolvedDept,
        matchedProfileName: matched?['full_name']?.toString(),
        matchedProfileEmail: matched?['email']?.toString(),
        matchedProfileAdmissionNo: matched?['admission_no']?.toString(),
      );
      return item;
    }).toList();

    if (status == null || status == 'all') {
      return allAlumni;
    }

    if (status == 'duplicates') {
      return allAlumni
          .where((item) =>
              item.possibleDuplicateOf != null ||
              item.duplicateReviewStatus == 'pending')
          .toList();
    }

    return allAlumni.where((item) {
      final s = item.verificationStatus.trim().toLowerCase();
      if (status == 'pending') {
        return s == 'pending' || s.isEmpty;
      }
      return s == status.toLowerCase();
    }).toList();
  }

  Future<void> resolveDuplicate({
    required String profileId,
    required String action, // 'clear', 'merge', 'reject'
    String? masterProfileId,
  }) async {
    try {
      await _c.rpc('resolve_duplicate_review', params: {
        'p_profile_id': profileId,
        'p_action': action,
        'p_master_profile_id': masterProfileId,
      });
    } catch (_) {
      // Fallback direct updates if RPC not deployed yet
      if (action == 'clear') {
        await _c.from('profiles').update({
          'duplicate_review_status': 'cleared',
          'possible_duplicate_of': null,
        }).eq('id', profileId);
      } else if (action == 'reject') {
        await _c.from('profiles').update({
          'verification_status': 'rejected',
          'duplicate_review_status': 'cleared',
          'is_active': false,
        }).eq('id', profileId);
      } else if (action == 'merge' && masterProfileId != null) {
        await _c
            .from('booking_requests')
            .update({'created_by': masterProfileId, 'user_id': masterProfileId})
            .or('created_by.eq.$profileId,user_id.eq.$profileId');
        await _c
            .from('user_activity_log')
            .update({'user_id': masterProfileId}).eq('user_id', profileId);
        await _c
            .from('donation_intents')
            .update({'user_id': masterProfileId}).eq('user_id', profileId);
        await _c.from('profiles').update({
          'duplicate_review_status': 'merged',
          'is_active': false,
          'verification_status': 'rejected',
        }).eq('id', profileId);
      }
    }

    final me = _c.auth.currentUser?.id;
    if (me != null) {
      try {
        await _c.from('audit_logs').insert({
          'actor_id': me,
          'action': 'alumni.duplicate_resolved',
          'entity_type': 'profiles',
          'entity_id': profileId,
          'details': {
            'action': action,
            'master_profile_id': masterProfileId,
          },
        });
      } catch (_) {}
    }
  }

  Future<List<AlumniClaimItem>> fetchAlumniClaims() async {
    final rows = await _c
        .from('admission_number_claims')
        .select()
        .order('created_at', ascending: false);
    return (rows as List).map((m) => AlumniClaimItem.fromMap(m)).toList();
  }

  Future<void> decideAlumniClaim({
    required String claimId,
    required bool approve,
    String? notes,
  }) async {
    final status = approve ? 'approved' : 'rejected';
    final me = _c.auth.currentUser?.id;
    final updateData = <String, dynamic>{
      'status': status,
      'reviewed_at': DateTime.now().toUtc().toIso8601String(),
      if (me != null) 'reviewed_by': me,
      if (notes != null && notes.trim().isNotEmpty) 'admin_notes': notes.trim(),
    };

    try {
      await _c
          .from('admission_number_claims')
          .update(updateData)
          .eq('id', claimId);
    } on PostgrestException catch (pe) {
      if (pe.message.contains('admin_notes')) {
        updateData.remove('admin_notes');
        await _c
            .from('admission_number_claims')
            .update(updateData)
            .eq('id', claimId);
      } else {
        rethrow;
      }
    }

    if (me != null) {
      try {
        final claim = await _c
            .from('admission_number_claims')
            .select('admission_no')
            .eq('id', claimId)
            .maybeSingle();
        await _c.from('audit_logs').insert({
          'actor_id': me,
          'action': 'alumni.claim_decided',
          'entity_type': 'admission_number_claims',
          'entity_id': claimId,
          'details': {
            'status': status,
            'admission_no': claim?['admission_no'],
            'notes': notes ?? 'N/A',
          },
        });
      } catch (_) {}
    }
  }

  Future<void> verifyAlumnus(
    String profileId, {
    required bool approve,
    String? notes,
    String? fullName,
    bool hasPendingBranchReview = false,
  }) async {
    final newStatus = approve ? 'verified' : 'rejected';
    final updatePayload = <String, dynamic>{
      'verification_status': newStatus,
      'is_active': approve,
      if (approve && hasPendingBranchReview) 'branch_review_status': 'approved',
      if (approve) 'duplicate_review_status': 'cleared',
    };

    await _c.from('profiles').update(updatePayload).eq('id', profileId);

    // Notify alumnus in their Activity Journey timeline
    try {
      await _c.from('user_activity_log').insert({
        'user_id': profileId,
        'action_type': 'registration',
        'title': approve
            ? 'Alumnus Membership Verified'
            : 'Alumnus Verification Rejected',
        'description': approve
            ? 'Your alumni profile has been verified by the IIT (ISM) Alumni Cell.'
            : 'Verification could not be completed.${notes != null && notes.trim().isNotEmpty ? " Reason: ${notes.trim()}" : ""}',
        'reference_id': profileId,
      });
    } catch (_) {}

    try {
      final me = _c.auth.currentUser?.id;
      if (me != null) {
        await _c.from('audit_logs').insert({
          'actor_id': me,
          'action': 'alumni.verification',
          'entity_type': 'profiles',
          'entity_id': profileId,
          'details': {
            'status': newStatus,
            if (fullName != null) 'full_name': fullName,
            'notes': notes ?? 'N/A',
          },
        });
      }
    } catch (_) {}
  }

  Future<void> updateProfile(String id, {String? role, bool? isActive}) async {
    final values = <String, dynamic>{
      if (role != null) 'role': role,
      if (isActive != null) 'is_active': isActive,
    };
    if (values.isEmpty) return;
    await _c.from('profiles').update(values).eq('id', id);
  }

  /// Account creation needs the service-role key, so it runs inside the
  /// `admin-create-user` Edge Function, which re-checks `admin.manage`.
  Future<void> createAdmin({
    required String email,
    required String fullName,
    required String role,
    required String password,
  }) async {
    final res = await _c.functions.invoke('admin-create-user', body: {
      'email': email,
      'full_name': fullName,
      'role': role,
      'password': password,
    });
    final d = res.data;
    if (d is Map && d['error'] != null) throw Exception('${d['error']}');
  }

  Future<Map<String, Set<String>>> rolePermissions() async {
    final rows = await _c.from('role_permissions').select();
    final out = <String, Set<String>>{
      'edc_admin': {},
      'dean_admin': {},
      'super_admin': {},
    };
    for (final r in rows) {
      out
          .putIfAbsent(r['role'] as String, () => {})
          .add(r['permission'] as String);
    }
    return out;
  }

  Future<void> setPermission(
      String role, String permission, bool granted) async {
    if (granted) {
      await _c.from('role_permissions').upsert(
          {'role': role, 'permission': permission},
          ignoreDuplicates: true);
    } else {
      await _c
          .from('role_permissions')
          .delete()
          .eq('role', role)
          .eq('permission', permission);
    }
  }

  Future<List<ApprovalStage>> workflows() async {
    final rows = await _c
        .from('approval_workflows')
        .select()
        .order('room_type')
        .order('stage_order');
    return rows.map(ApprovalStage.fromMap).toList();
  }

  Future<void> saveStage({
    String? id,
    required String roomType,
    required int order,
    required String name,
    required String authority,
    required String role,
    required bool active,
  }) async {
    final values = {
      'room_type': roomType,
      'stage_order': order,
      'stage_name': name,
      'authority_label': authority,
      'approver_role': role,
      'is_active': active,
    };
    if (id == null) {
      await _c.from('approval_workflows').insert(values);
    } else {
      await _c.from('approval_workflows').update(values).eq('id', id);
    }
  }

  Future<void> deleteStage(String id) async {
    await _c.from('approval_workflows').delete().eq('id', id);
  }

  Future<List<AuditEntry>> audit({int limit = 100}) async {
    final rows = await _c
        .from('audit_logs')
        .select('*, actor:profiles!actor_id(full_name)')
        .order('created_at', ascending: false)
        .limit(limit);
    return rows.map(AuditEntry.fromMap).toList();
  }
}
