import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/booking.dart';

class DashboardRepository {
  DashboardRepository(this._c);
  final SupabaseClient _c;

  Future<Map<String, int>> stats() async {
    final map = <String, int>{};
    try {
      final res = await _c.rpc('dashboard_stats');
      final m = Map<String, dynamic>.from(res as Map);
      map.addAll(m.map((k, v) => MapEntry(k, (v as num).toInt())));
    } catch (_) {}

    // Ensure pending_alumni, duplicate_alumni, pending_claims are always populated accurately
    if (!map.containsKey('pending_alumni')) {
      try {
        final rows = await _c
            .from('profiles')
            .select('verification_status, possible_duplicate_of, duplicate_review_status')
            .eq('role', 'alumni');
        var pending = 0;
        var dups = 0;
        for (final r in rows) {
          final vs = (r['verification_status'] ?? 'pending').toString().toLowerCase();
          if (vs == 'pending' || vs.isEmpty) pending++;
          if (r['possible_duplicate_of'] != null ||
              r['duplicate_review_status'] == 'pending') {
            dups++;
          }
        }
        map['pending_alumni'] = pending;
        map['duplicate_alumni'] = dups;
      } catch (_) {}
    }

    if (!map.containsKey('pending_claims')) {
      try {
        final claims = await _c
            .from('admission_number_claims')
            .select('id')
            .eq('status', 'pending');
        map['pending_claims'] = (claims as List).length;
      } catch (_) {}
    }

    return map;
  }

  Future<List<BookingRequest>> upcomingArrivals({int limit = 5}) async {
    final rows = await _c
        .from('booking_requests')
        .select()
        .inFilter('status', ['APPROVED', 'CONFIRMED', 'approved', 'confirmed'])
        .gte('arrival_at', DateTime.now().toUtc().toIso8601String())
        .order('arrival_at')
        .limit(limit);
    return rows.map(BookingRequest.fromMap).toList();
  }

  Future<List<AuditEntry>> recentActivity({int limit = 8}) async {
    final rows = await _c
        .from('audit_logs')
        .select('*, actor:profiles!actor_id(full_name)')
        .order('created_at', ascending: false)
        .limit(limit);
    return rows.map(AuditEntry.fromMap).toList();
  }
}
