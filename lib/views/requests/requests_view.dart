import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../core/widgets/common.dart';
import '../../data/models/booking.dart';
import '../../viewmodels/request_viewmodel.dart';
import '../../viewmodels/session_viewmodel.dart';
import 'request_tile.dart';

@visibleForTesting
List<String> incomingStatusesForStage(String? stage) {
  final u = (stage ?? '').trim().toUpperCase();
  if (u == 'PENDING' || u == 'AWAITING_APPROVAL_EDC' || u == 'PENDING_EDC' || u == 'SUBMITTED') {
    return const [
      'AWAITING_APPROVAL_EDC',
      'PENDING_EDC',
      'SUBMITTED',
      'PENDING',
      'pending_edc',
      'submitted',
      'pending',
    ];
  }
  if (u == 'PENDING_DEAN' || u == 'AWAITING' || u == 'AWAITING_APPROVAL') {
    return const [
      'PENDING_DEAN',
      'AWAITING_APPROVAL',
      'pending_dean',
      'awaiting_approval',
    ];
  }
  if (u == 'DEAN_APPROVED' || u == 'APPROVED_BY_DEAN') {
    return const [
      'APPROVED_BY_DEAN',
      'DEAN_APPROVED',
      'dean_approved',
      'approved_by_dean',
    ];
  }
  return const [
    'AWAITING_APPROVAL_EDC',
    'PENDING_EDC',
    'SUBMITTED',
    'PENDING',
    'pending_edc',
    'submitted',
    'pending',
    'PENDING_DEAN',
    'AWAITING_APPROVAL',
    'pending_dean',
    'awaiting_approval',
    'APPROVED_BY_DEAN',
    'DEAN_APPROVED',
    'dean_approved',
    'approved_by_dean',
  ];
}

@visibleForTesting
String incomingStageDropdownValue(List<String> statuses) {
  if (statuses.isEmpty) return 'all';
  final upper = statuses.map((s) => s.toUpperCase()).toSet();
  final hasEdc = upper.contains('AWAITING_APPROVAL_EDC') ||
      upper.contains('PENDING_EDC') ||
      upper.contains('PENDING') ||
      upper.contains('SUBMITTED');
  final hasDean =
      upper.contains('PENDING_DEAN') || upper.contains('AWAITING_APPROVAL');
  final hasDeanApproved =
      upper.contains('APPROVED_BY_DEAN') || upper.contains('DEAN_APPROVED');
  final stageCount = (hasEdc ? 1 : 0) + (hasDean ? 1 : 0) + (hasDeanApproved ? 1 : 0);
  if (stageCount != 1) return 'all';
  if (hasEdc) return 'pending_edc';
  if (hasDean) return 'pending_dean';
  return 'dean_approved';
}

/// Incoming requests: Pending + Awaiting Approval.
class RequestsView extends ConsumerStatefulWidget {
  const RequestsView({super.key, this.initialStatus});
  final String? initialStatus;

  @override
  ConsumerState<RequestsView> createState() => _RequestsViewState();
}

class _RequestsViewState extends ConsumerState<RequestsView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _applyStatus(widget.initialStatus);
    });
  }

  @override
  void didUpdateWidget(covariant RequestsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialStatus != oldWidget.initialStatus) {
      _applyStatus(widget.initialStatus);
    }
  }

  void _applyStatus(String? s) {
    final notifier = ref.read(incomingFilterProvider.notifier);
    notifier.setStatuses(incomingStatusesForStage(s));
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(incomingRequestsProvider);
    final notifier = ref.read(incomingFilterProvider.notifier);
    final filter = ref.watch(incomingFilterProvider);

    return PageScaffold(
      title: 'Incoming requests',
      subtitle: 'Requisitions pending or awaiting approval',
      actions: [
        IconButton(
          tooltip: 'Refresh requests',
          icon: const Icon(Icons.refresh),
          onPressed: () => ref.invalidate(incomingRequestsProvider),
        ),
        if (ref.can(Perm.requestCreate))
          FilledButton.icon(
            onPressed: () => context.go('/requests/new'),
            icon: const Icon(Icons.add),
            label: const Text('New requisition'),
          ),
      ],
      child: Column(children: [
        Wrap(spacing: 10, runSpacing: 10, children: [
          SizedBox(
            width: 280,
            child: TextField(
              decoration: const InputDecoration(
                  hintText: 'Search name, reference, organisation',
                  prefixIcon: Icon(Icons.search)),
              onChanged: notifier.setQuery,
            ),
          ),
          SizedBox(
            width: 200,
            child: DropdownButtonFormField<String?>(
              value: filter.roomType,
              decoration: const InputDecoration(labelText: 'Room type'),
              items: [
                const DropdownMenuItem(value: null, child: Text('All')),
                for (final e in roomTypes.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: notifier.setRoomType,
            ),
          ),
          SizedBox(
            width: 220,
            child: DropdownButtonFormField<String>(
              value: incomingStageDropdownValue(filter.statuses),
              decoration: const InputDecoration(labelText: 'Stage'),
              items: const [
                DropdownMenuItem(value: 'all', child: Text('All open')),
                DropdownMenuItem(value: 'pending_edc', child: Text('Pending EDC')),
                DropdownMenuItem(value: 'pending_dean', child: Text('Pending Dean')),
                DropdownMenuItem(value: 'dean_approved', child: Text('Dean Approved')),
              ],
              onChanged: (v) =>
                  notifier.setStatuses(incomingStatusesForStage(v)),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        Expanded(
            child: _RequestList(
                value: list,
                onRetry: () => ref.invalidate(incomingRequestsProvider))),
      ]),
    );
  }
}

class _RequestList extends StatelessWidget {
  const _RequestList({required this.value, required this.onRetry});
  final AsyncValue<List<BookingRequest>> value;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return AsyncBody<List<BookingRequest>>(
      value: value,
      onRetry: onRetry,
      isEmpty: (l) => l.isEmpty,
      emptyMessage: 'No requests to review.',
      emptyIcon: Icons.fact_check_outlined,
      data: (l) => RefreshIndicator(
        onRefresh: () async => onRetry(),
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 24),
          itemCount: l.length,
          itemBuilder: (_, i) => RequestTile(request: l[i]),
        ),
      ),
    );
  }
}
