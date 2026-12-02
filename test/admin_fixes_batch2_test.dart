import 'package:alumini_app/core/constants.dart';
import 'package:alumini_app/core/providers.dart';
import 'package:alumini_app/core/router/admin_back_handler.dart';
import 'package:alumini_app/core/widgets/admin_exit_dialog.dart';
import 'package:alumini_app/data/models/booking.dart';
import 'package:alumini_app/data/models/notice.dart';
import 'package:alumini_app/data/models/profile.dart';
import 'package:alumini_app/data/repositories/notice_repository.dart';
import 'package:alumini_app/viewmodels/session_viewmodel.dart';
import 'package:alumini_app/views/notices/notices_view.dart';
import 'package:alumini_app/views/requests/history_view.dart';
import 'package:alumini_app/views/requests/request_tile.dart';
import 'package:alumini_app/views/requests/requests_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeNoticeRepo extends NoticeRepository {
  _FakeNoticeRepo(this._items)
      : super(
          SupabaseClient(
            'https://x.supabase.co',
            'anon',
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          ),
        );
  final List<Notice> _items;
  final List<Notice> deletedNotices = [];

  @override
  Future<List<Notice>> list({
    String? status,
    String? category,
    String query = '',
    bool activeOnly = false,
    int limit = 200,
  }) async =>
      _items;

  @override
  Future<void> delete(Notice notice) async {
    deletedNotices.add(notice);
  }
}

class _FakeSessionNotifier extends SessionViewModel {
  _FakeSessionNotifier(this._session);
  final AdminSession _session;

  @override
  Future<AdminSession?> build() async => _session;
}

void main() {
  group('History & Requests pending filter mapping', () {
    test('History Pending filter includes EDC, Dean, and Dean-approved open statuses', () {
      final statuses = historyStatusesForFilter('pending');
      expect(statuses, contains('pending'));
      expect(statuses, contains('PENDING'));
      expect(statuses, contains('AWAITING_APPROVAL_EDC'));
      expect(statuses, contains('PENDING_DEAN'));
      expect(statuses, contains('awaiting_approval'));
      expect(statuses, contains('APPROVED_BY_DEAN'));
      expect(historyDropdownValue(statuses), 'pending');
    });

    test('History dropdown value matches expanded approved/rejected/cancelled/all', () {
      expect(historyDropdownValue(const []), isNull);
      expect(
        historyDropdownValue(historyStatusesForFilter('approved')),
        'approved',
      );
      expect(
        historyDropdownValue(historyStatusesForFilter('rejected')),
        'rejected',
      );
      expect(
        historyDropdownValue(historyStatusesForFilter('cancelled')),
        'cancelled',
      );
    });

    test('Requests stage filter maps pending_edc, pending_dean, dean_approved & all accurately', () {
      final edc = incomingStatusesForStage('pending_edc');
      expect(edc, contains('pending'));
      expect(edc, contains('AWAITING_APPROVAL_EDC'));
      expect(incomingStageDropdownValue(edc), 'pending_edc');

      final dean = incomingStatusesForStage('pending_dean');
      expect(dean, contains('PENDING_DEAN'));
      expect(incomingStageDropdownValue(dean), 'pending_dean');

      final deanApproved = incomingStatusesForStage('dean_approved');
      expect(deanApproved, contains('APPROVED_BY_DEAN'));
      expect(incomingStageDropdownValue(deanApproved), 'dean_approved');

      final allOpen = incomingStatusesForStage('all');
      expect(allOpen, containsAll(['pending', 'PENDING_DEAN', 'APPROVED_BY_DEAN']));
      expect(incomingStageDropdownValue(allOpen), 'all');
    });
  });

  group('AdminBackHandler & AdminExitConfirmationDialog', () {
    test('Navigates from any top-level fragment back to /dashboard', () {
      expect(resolveAdminBackRoute('/notices'), '/dashboard');
      expect(resolveAdminBackRoute('/requests'), '/dashboard');
      expect(resolveAdminBackRoute('/alumni'), '/dashboard');
      expect(resolveAdminBackRoute('/history'), '/dashboard');
      expect(resolveAdminBackRoute('/reports'), '/dashboard');
      expect(resolveAdminBackRoute('/tariffs'), '/dashboard');
      expect(resolveAdminBackRoute('/admin'), '/dashboard');
    });

    test('Navigates from detail/editor sub-routes back to section root', () {
      expect(resolveAdminBackRoute('/requests/req-1'), '/requests');
      expect(resolveAdminBackRoute('/requests/new'), '/requests');
      expect(resolveAdminBackRoute('/notices/new'), '/notices');
      expect(resolveAdminBackRoute('/notices/n-1/edit'), '/notices');
    });

    test('Returns null on /dashboard to trigger exit confirmation', () {
      expect(resolveAdminBackRoute('/dashboard'), isNull);
    });

    testWidgets('AdminExitConfirmationDialog Stay/Exit buttons return expected booleans', (tester) async {
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await showDialog<bool>(
                    context: ctx,
                    builder: (_) => const AdminExitConfirmationDialog(),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Leave IIT (ISM) Admin App?'), findsOneWidget);

      await tester.tap(find.text('Stay'));
      await tester.pumpAndSettle();
      expect(result, isFalse);

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Exit'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });
  });

  group('Notice delete & storage path normalization', () {
    test('NoticeRepository.normalizeStoragePath strips leading slashes and bucket prefix', () {
      expect(
        NoticeRepository.normalizeStoragePath('uid-1/12345.jpg'),
        'uid-1/12345.jpg',
      );
      expect(
        NoticeRepository.normalizeStoragePath('/notices/uid-1/12345.jpg'),
        'uid-1/12345.jpg',
      );
      expect(
        NoticeRepository.normalizeStoragePath('notices/uid-1/12345.png'),
        'uid-1/12345.png',
      );
    });

    testWidgets('NoticesView menu includes Delete and triggers deletion with confirmation', (tester) async {
      final notice = Notice(
        id: 'notice-1',
        title: 'Centenary Hostel Maintenance',
        description: 'Notice with attached image',
        category: 'Maintenance',
        publishDate: DateTime(2026, 12, 1),
        status: 'published',
        createdBy: 'dean-1',
        createdAt: DateTime(2026, 12, 1),
        imagePath: 'dean-1/poster.jpg',
      );
      final fakeRepo = _FakeNoticeRepo([notice]);
      final session = AdminSession(
        profile: const Profile(
          id: 'dean-1',
          fullName: 'Dean Admin',
          email: 'dean@iitism.ac.in',
          role: AdminRole.dean,
          isActive: true,
        ),
        permissions: const {Perm.noticeView, Perm.noticeManage},
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            noticeRepositoryProvider.overrideWithValue(fakeRepo),
            sessionProvider.overrideWith(() => _FakeSessionNotifier(session)),
          ],
          child: const MaterialApp(
            home: Scaffold(body: NoticesView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Centenary Hostel Maintenance'), findsOneWidget);

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();

      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Unpublish'), findsOneWidget);
      expect(find.text('Archive'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Delete Notice'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(fakeRepo.deletedNotices.length, 1);
      expect(fakeRepo.deletedNotices.first.id, 'notice-1');
    });
  });

  group('Status labels & narrow card layout', () {
    test('RequestStatus.label omits "Needs Final EDC Approval" and keeps 3-stage flow', () {
      expect(RequestStatus.label('PENDING'), 'Pending EDC');
      expect(RequestStatus.label('PENDING_DEAN'), 'Pending Dean');
      expect(RequestStatus.label('APPROVED_BY_DEAN'), 'Dean Approved');
      expect(RequestStatus.label('DEAN_APPROVED'), 'Dean Approved');
      expect(
        RequestStatus.label('APPROVED_BY_DEAN').toLowerCase(),
        isNot(contains('needs final edc')),
      );
      expect(RequestStatus.label('APPROVED'), 'Approved');
    });

    testWidgets('RequestTile renders cleanly on narrow mobile width with Dean Approved & Guest Stay', (tester) async {
      final req = BookingRequest(
        id: 'req-1',
        reference: 'SAH-2026-000123',
        visitorName: 'Aryan Sharma',
        address: 'Dhanbad',
        nationality: 'indian',
        mobile: '+919876543210',
        purpose: 'official',
        personsLodging: 2,
        personsFood: 2,
        childrenUnder12: 0,
        guestDetails: const [],
        numRooms: 1,
        category: 'C',
        subCategory: '',
        roomType: 'standard',
        arrivalAt: DateTime(2026, 12, 10, 12),
        departureAt: DateTime(2026, 12, 12, 10),
        lodgingBilledTo: 'visitor',
        foodBilledTo: 'visitor',
        isStudentGuest: false,
        forwardedByDsw: false,
        extendedStayApproved: false,
        indenterName: 'Aryan Sharma',
        status: 'APPROVED_BY_DEAN',
        currentStage: 3,
        createdAt: DateTime(2026, 12, 2),
        facilityType: 'sah',
        bookedForType: 'other',
        guestName: 'Rohan Verma',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 340,
                child: RequestTile(request: req),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SAH'), findsOneWidget);
      expect(find.text('SAH-2026-000123'), findsOneWidget);
      expect(find.text('Guest Stay'), findsOneWidget);
      expect(find.text('Dean Approved'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
