import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../../viewmodels/dashboard_viewmodel.dart';
import '../../viewmodels/session_viewmodel.dart';

class DashboardView extends ConsumerWidget {
  const DashboardView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(dashboardProvider);
    final session = ref.session;
    final name = session?.profile.fullName ?? '';

    return PageScaffold(
      title: 'Welcome${name.isEmpty ? '' : ', ${name.split(' ').first}'}',
      subtitle:
          '${session?.profile.role.label ?? ''} - live institutional overview',
      actions: [
        IconButton(
          tooltip: 'Refresh',
          icon: const Icon(Icons.refresh),
          onPressed: () => ref.invalidate(dashboardProvider),
        ),
      ],
      child: AsyncBody(
        value: data,
        onRetry: () => ref.invalidate(dashboardProvider),
        data: (d) => RefreshIndicator(
          onRefresh: () async => ref.refresh(dashboardProvider.future),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              _QuickActions(ref: ref),
              const SizedBox(height: 14),
              _StatGrid(stats: d.stats, ref: ref),
              const SizedBox(height: 14),
              LayoutBuilder(builder: (context, c) {
                final wide = c.maxWidth > 820;
                final left = Column(children: [
                  if (ref.can(Perm.noticeView))
                    SectionCard(
                      title: 'Published notices',
                      trailing: TextButton(
                          onPressed: () => context.go('/notices'),
                          child: const Text('View all')),
                      child: d.notices.isEmpty
                          ? const EmptyView(
                              message: 'No published notices.',
                              icon: Icons.campaign_outlined)
                          : Column(children: [
                              for (final n in d.notices)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(Icons.campaign_outlined,
                                      color: AppColors.gold),
                                  title: Text(n.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis),
                                  subtitle: Text(
                                      '${n.category} - ${fmtDate(n.publishDate)}'),
                                ),
                            ]),
                    ),
                  if (ref.can(Perm.requestView))
                    SectionCard(
                      title: 'Upcoming arrivals',
                      child: d.arrivals.isEmpty
                          ? const EmptyView(
                              message: 'No approved arrivals scheduled.',
                              icon: Icons.luggage_outlined)
                          : Column(children: [
                              for (final r in d.arrivals)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  onTap: () => context.go('/requests/${r.id}'),
                                  leading: const Icon(Icons.login,
                                      color: AppColors.success),
                                  title: Text(r.visitorName),
                                  subtitle: Text(
                                      '${r.reference} - ${roomTypes[r.roomType]} - ${fmtDateTime(r.arrivalAt)}'),
                                ),
                            ]),
                    ),
                ]);
                final right = ref.can(Perm.reportView)
                    ? SectionCard(
                        title: 'Recent activity',
                        child: d.activity.isEmpty
                            ? const EmptyView(
                                message: 'No activity recorded yet.',
                                icon: Icons.timeline)
                            : Column(children: [
                                for (final a in d.activity)
                                  ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    dense: true,
                                    leading: const Icon(Icons.circle,
                                        size: 10, color: AppColors.gold),
                                    title: Text(a.description),
                                    subtitle: Text(
                                        '${a.actorName ?? 'System'} - ${fmtDateTime(a.createdAt)}'),
                                  ),
                              ]),
                      )
                    : const SizedBox.shrink();
                if (!wide) return Column(children: [left, right]);
                return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: left),
                      const SizedBox(width: 14),
                      Expanded(child: right),
                    ]);
              }),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.ref});
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final actions = <Widget>[
      if (ref.can(Perm.requestCreate))
        FilledButton.icon(
            onPressed: () => context.go('/requests/new'),
            icon: const Icon(Icons.add),
            label: const Text('New requisition')),
      if (ref.can(Perm.requestView))
        OutlinedButton.icon(
            onPressed: () => context.go('/requests'),
            icon: const Icon(Icons.fact_check_outlined),
            label: const Text('Review requests')),
      OutlinedButton.icon(
          onPressed: () => context.go('/alumni?filter=pending'),
          icon: const Icon(Icons.verified_user_outlined),
          label: const Text('Verify alumni')),
      if (ref.can(Perm.noticeManage))
        OutlinedButton.icon(
            onPressed: () => context.go('/notices/new'),
            icon: const Icon(Icons.upload_file),
            label: const Text('Upload notice')),
      if (ref.can(Perm.reportView))
        OutlinedButton.icon(
            onPressed: () => context.go('/reports'),
            icon: const Icon(Icons.download),
            label: const Text('Reports & exports')),
    ];
    return Wrap(spacing: 10, runSpacing: 10, children: actions);
  }
}

class _StatGrid extends StatelessWidget {
  const _StatGrid({required this.stats, required this.ref});
  final Map<String, int> stats;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final session = ref.session;
    final isDean = session?.profile.role.db == 'dean_admin';

    final cards = <_Stat>[
      if (ref.can(Perm.noticeView))
        _Stat('Published notices', stats['published_notices'] ?? 0,
            Icons.campaign, AppColors.navy, '/notices'),
      if (ref.can(Perm.requestView)) ...[
        if (!isDean) ...[
          _Stat('Pending requests', stats['pending'] ?? 0, Icons.hourglass_top,
              AppColors.warning, '/requests?status=pending_edc'),
          _Stat('Forwarded to Dean', stats['forwarded_dean'] ?? 0, Icons.forward_to_inbox,
              AppColors.warning, '/requests?status=pending_dean'),
          _Stat('Dean Approved', stats['dean_approved'] ?? 0, Icons.verified_outlined,
              AppColors.warning, '/requests?status=dean_approved'),
        ] else ...[
          _Stat('Pending with Dean', stats['pending'] ?? 0, Icons.gavel,
              AppColors.warning, '/requests?status=pending_dean'),
        ],
        _Stat('Approved bookings', stats['approved'] ?? 0, Icons.check_circle,
            AppColors.success, '/history?status=approved'),
        _Stat('Rejected requests', stats['rejected'] ?? 0, Icons.cancel,
            AppColors.danger, '/history?status=rejected'),
        _Stat('Cancelled requests', stats['cancelled'] ?? 0, Icons.block,
            AppColors.muted, '/history?status=cancelled'),
      ],
      if (!isDean) ...[
        _Stat('Pending alumni', stats['pending_alumni'] ?? 0,
            Icons.how_to_reg_outlined, AppColors.warning, '/alumni?filter=pending'),
        _Stat('Duplicate flags', stats['duplicate_alumni'] ?? 0,
            Icons.warning_amber_outlined, AppColors.warning, '/alumni?filter=duplicates'),
        _Stat('Admission claims', stats['pending_claims'] ?? 0,
            Icons.assignment_ind_outlined, AppColors.navy, '/alumni?filter=claims'),
      ],
    ];

    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      // Responsive: 2 columns on phones/tablets (< 900px), 3 columns on wide screens
      final crossAxisCount = width < 900 ? 2 : 3;
      const spacing = 12.0;
      final cardWidth = (width - ((crossAxisCount - 1) * spacing)) / crossAxisCount;

      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final c in cards)
            SizedBox(
              width: cardWidth,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.line),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x060B2545),
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => context.go(c.path),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                      child: Row(children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                              color: AppColors.tint(c.color, 0.12),
                              borderRadius: BorderRadius.circular(10)),
                          child: Icon(c.icon, color: c.color, size: 22),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${c.value}',
                                    style: const TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.navy)),
                                const SizedBox(height: 2),
                                Text(c.label,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 11.5, color: AppColors.muted)),
                              ]),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    });
  }
}

class _Stat {
  const _Stat(this.label, this.value, this.icon, this.color, this.path);
  final String label;
  final int value;
  final IconData icon;
  final Color color;
  final String path;
}
