import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/providers.dart';
import '../data/models/booking.dart';
import '../data/models/profile.dart';
import '../data/models/tariff.dart';
import 'busy.dart';
import 'dashboard_viewmodel.dart';

final profilesProvider = FutureProvider.autoDispose<List<Profile>>(
    (ref) => ref.watch(adminRepositoryProvider).profiles());

final alumniFilterStatusProvider = StateProvider<String>((ref) => 'pending');
final alumniSearchQueryProvider = StateProvider<String>((ref) => '');

final allAlumniVerificationsProvider =
    FutureProvider.autoDispose<List<AlumniVerificationItem>>((ref) {
  final client = ref.watch(supabaseClientProvider);
  final channel = client
      .channel('public:profiles_alumni_admin')
      .onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'profiles',
        callback: (_) => ref.invalidateSelf(),
      )
      .subscribe();
  ref.onDispose(() => client.removeChannel(channel));

  return ref
      .watch(adminRepositoryProvider)
      .fetchAlumniVerifications(status: 'all');
});

final alumniVerificationsProvider =
    Provider.autoDispose<AsyncValue<List<AlumniVerificationItem>>>((ref) {
  final allAsync = ref.watch(allAlumniVerificationsProvider);
  final status = ref.watch(alumniFilterStatusProvider);
  final query = ref.watch(alumniSearchQueryProvider).trim().toLowerCase();

  return allAsync.whenData((all) {
    Iterable<AlumniVerificationItem> filtered;
    if (status == 'all') {
      filtered = all;
    } else if (status == 'duplicates') {
      filtered = all.where((item) =>
          item.possibleDuplicateOf != null ||
          item.duplicateReviewStatus == 'pending');
    } else {
      filtered = all.where((item) {
        final s = item.verificationStatus.trim().toLowerCase();
        if (status == 'pending') {
          return s == 'pending' || s.isEmpty;
        }
        return s == status.toLowerCase();
      });
    }

    if (query.isEmpty) return filtered.toList();

    return filtered.where((item) {
      return item.fullName.toLowerCase().contains(query) ||
          (item.admissionNo?.toLowerCase().contains(query) ?? false) ||
          item.email.toLowerCase().contains(query) ||
          (item.contactNo?.toLowerCase().contains(query) ?? false) ||
          item.displayCourse.toLowerCase().contains(query) ||
          item.displayBranch.toLowerCase().contains(query) ||
          item.displayOrganisation.toLowerCase().contains(query) ||
          (item.city?.toLowerCase().contains(query) ?? false);
    }).toList();
  });
});

final alumniClaimsProvider =
    FutureProvider.autoDispose<List<AlumniClaimItem>>((ref) {
  final client = ref.watch(supabaseClientProvider);
  final channel = client
      .channel('public:admission_number_claims_admin')
      .onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'admission_number_claims',
        callback: (_) => ref.invalidateSelf(),
      )
      .subscribe();
  ref.onDispose(() => client.removeChannel(channel));

  return ref.watch(adminRepositoryProvider).fetchAlumniClaims();
});

final alumniFilterCountsProvider = Provider.autoDispose<
    ({int pending, int duplicates, int claims, int verified, int rejected, int all})>((ref) {
  final all = ref.watch(allAlumniVerificationsProvider).valueOrNull ?? const [];
  final claims = ref.watch(alumniClaimsProvider).valueOrNull ?? const [];

  var pending = 0;
  var duplicates = 0;
  var verified = 0;
  var rejected = 0;
  for (final item in all) {
    final s = item.verificationStatus.trim().toLowerCase();
    if (s == 'pending' || s.isEmpty) pending++;
    if (s == 'verified') verified++;
    if (s == 'rejected') rejected++;
    if (item.possibleDuplicateOf != null || item.duplicateReviewStatus == 'pending') {
      duplicates++;
    }
  }
  final pendingClaims =
      claims.where((c) => c.status.toLowerCase() == 'pending').length;

  return (
    pending: pending,
    duplicates: duplicates,
    claims: pendingClaims,
    verified: verified,
    rejected: rejected,
    all: all.length,
  );
});

final rolePermissionsProvider =
    FutureProvider.autoDispose<Map<String, Set<String>>>(
        (ref) => ref.watch(adminRepositoryProvider).rolePermissions());

final workflowsProvider = FutureProvider.autoDispose<List<ApprovalStage>>(
    (ref) => ref.watch(adminRepositoryProvider).workflows());

final auditLogProvider = FutureProvider.autoDispose<List<AuditEntry>>(
    (ref) => ref.watch(adminRepositoryProvider).audit());

class AdminActionsViewModel extends BusyNotifier {
  Future<Outcome> createAdmin({
    required String email,
    required String fullName,
    required String role,
    required String password,
  }) =>
      run(() async {
        if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email.trim())) {
          throw Exception('Please enter a valid email ID.');
        }
        if (fullName.trim().length < 3) throw Exception('Enter the full name.');
        if (password.length < 12) {
          throw Exception('Initial password must be at least 12 characters.');
        }
        await ref.read(adminRepositoryProvider).createAdmin(
            email: email.trim(),
            fullName: fullName.trim(),
            role: role,
            password: password);
        ref.invalidate(profilesProvider);
        return 'Administrator account created. Share the initial password securely.';
      });

  Future<Outcome> updateProfile(String id, {String? role, bool? isActive}) =>
      run(() async {
        await ref
            .read(adminRepositoryProvider)
            .updateProfile(id, role: role, isActive: isActive);
        ref.invalidate(profilesProvider);
        return 'Account updated.';
      });

  Future<Outcome> setPermission(String role, String permission, bool granted) =>
      run(() async {
        await ref
            .read(adminRepositoryProvider)
            .setPermission(role, permission, granted);
        ref.invalidate(rolePermissionsProvider);
        return null;
      });

  Future<Outcome> saveStage({
    String? id,
    required String roomType,
    required int order,
    required String name,
    required String authority,
    required String role,
    required bool active,
  }) =>
      run(() async {
        if (name.trim().isEmpty) throw Exception('Stage name is required.');
        if (order < 1) throw Exception('Stage order must be 1 or higher.');
        await ref.read(adminRepositoryProvider).saveStage(
            id: id,
            roomType: roomType,
            order: order,
            name: name.trim(),
            authority: authority.trim(),
            role: role,
            active: active);
        ref.invalidate(workflowsProvider);
        return 'Approval stage saved. It applies to new requests only.';
      });

  Future<Outcome> deleteStage(String id) => run(() async {
        await ref.read(adminRepositoryProvider).deleteStage(id);
        ref.invalidate(workflowsProvider);
        return 'Approval stage removed. It applies to new requests only.';
      });

  Future<Outcome> verifyAlumnus(
    String id, {
    required bool approve,
    String? notes,
    String? fullName,
    bool hasPendingBranchReview = false,
  }) =>
      run(() async {
        await ref.read(adminRepositoryProvider).verifyAlumnus(
              id,
              approve: approve,
              notes: notes,
              fullName: fullName,
              hasPendingBranchReview: hasPendingBranchReview,
            );
        ref.invalidate(allAlumniVerificationsProvider);
        ref.invalidate(dashboardProvider);
        ref.invalidate(auditLogProvider);
        return approve
            ? 'Alumnus profile verified successfully.'
            : 'Alumnus profile rejected.';
      });

  Future<Outcome> resolveDuplicate({
    required String profileId,
    required String action,
    String? masterProfileId,
  }) =>
      run(() async {
        await ref.read(adminRepositoryProvider).resolveDuplicate(
              profileId: profileId,
              action: action,
              masterProfileId: masterProfileId,
            );
        ref.invalidate(allAlumniVerificationsProvider);
        ref.invalidate(dashboardProvider);
        ref.invalidate(auditLogProvider);
        if (action == 'clear') {
          return 'Profile cleared: marked as distinct person (not a duplicate).';
        } else if (action == 'reject') {
          return 'Duplicate registration rejected.';
        } else {
          return 'Profile successfully merged into master account.';
        }
      });

  Future<Outcome> decideClaim({
    required String claimId,
    required bool approve,
    String? notes,
  }) =>
      run(() async {
        await ref.read(adminRepositoryProvider).decideAlumniClaim(
              claimId: claimId,
              approve: approve,
              notes: notes,
            );
        ref.invalidate(alumniClaimsProvider);
        ref.invalidate(dashboardProvider);
        ref.invalidate(auditLogProvider);
        return approve ? 'Claim approved.' : 'Claim rejected.';
      });
}

final adminActionsProvider = NotifierProvider<AdminActionsViewModel, BusyState>(
    AdminActionsViewModel.new);
