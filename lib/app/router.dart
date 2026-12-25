import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../features/account/ui/account_screen.dart';
import '../features/account/ui/me_profile_screen.dart';
import '../features/account/ui/edit_details_screen.dart';
import '../features/account/ui/keep_account_screen.dart';
import '../features/assistant/assistant_screen.dart';
import '../features/assistant/tools_screens.dart';
import '../features/auth/ui/auth_screens.dart';
import '../features/booking/ui/appointments_screen.dart';
import '../features/edge/ui/edge_new_screen.dart';
import '../features/edge/ui/edge_request_screen.dart';
import '../features/edge/ui/edge_screen.dart';
import '../features/booking/ui/book_screen.dart';
import '../features/business/company_screen.dart';
import '../features/jobs/applications_screen.dart';
import '../features/jobs/career_screen.dart';
import '../features/jobs/employer_page.dart';
import '../core/widgets/motion.dart';
import '../features/jobs/job_page.dart';
import '../features/jobs/jobs_board.dart';
import '../features/jobs/jobs_screen.dart';
import '../features/jobs/listings_screens.dart';
import '../features/business/membership_screen.dart';
import '../features/chat/chat_screens.dart';
import '../features/explore/ui/explore_screen.dart';
import '../features/dentist_profile/ui/become_dentist_screen.dart';
import '../features/dentist_profile/ui/my_profile_screen.dart';
import '../features/dentist_profile/ui/registration_screen.dart';
import '../features/dentist_profile/ui/section_editors.dart';
import '../features/find/ui/find_screen.dart';
import '../features/find/ui/how_screen.dart';
import '../features/find/ui/profile_screen.dart';
import '../features/home/home_screen.dart';
import '../features/notifications/ui/notifications_screen.dart';
import '../features/records/ui/record_screen.dart';
import '../features/records/ui/records_screen.dart';
import '../features/invite/ui/invite_screen.dart';
import '../features/verification/ui/verification_screen.dart';
import '../shells/dock.dart';
import '../shells/tab_slider.dart';
import 'config.dart';
import '../features/booking/ui/appointment_detail_screen.dart';
import '../features/payments/ui/checkout_screen.dart';
import '../features/payments/ui/payments_screen.dart';
import 'splash.dart';

const _authPaths = {'/welcome', '/login', '/join', '/register', '/register/dentist', '/forgot'};
const _publicPaths = {..._authPaths, '/browse', '/how'};

bool _isPublic(String loc) => _publicPaths.contains(loc) || loc.startsWith('/invite/') || loc.startsWith('/dentists/');

/// Pure redirect rules (tested in test/router_test.dart).
/// While the session restores, everything waits on /splash and then continues where it was going
/// (an invite app link, for example).
String? redirectFor(
  Uri uri, {
  required bool restored,
  required bool signedIn,
  required bool isDentist,
  String? pendingInvite,
  bool expired = false,
  bool deleting = false,
}) {
  final loc = uri.path;
  if (!restored) return loc == '/splash' ? null : '/splash?from=${Uri.encodeComponent(uri.toString())}';
  if (loc == '/splash') {
    final target = uri.queryParameters['from'] ?? (signedIn ? '/home' : '/welcome');
    return redirectFor(
          Uri.parse(target),
          restored: true,
          signedIn: signedIn,
          isDentist: isDentist,
          pendingInvite: pendingInvite,
          deleting: deleting,
        ) ??
        target;
  }
  // A session the server ended goes to Log in, which says why.
  if (!signedIn) return _isPublic(loc) ? null : (expired ? '/login' : '/welcome');
  // Waiting to be deleted: the server refuses everything but "Keep my account" and signing out.
  if (deleting) return loc == '/account/keep' ? null : '/account/keep';
  if (loc == '/account/keep') return '/home';
  if (_authPaths.contains(loc)) return pendingInvite != null ? '/invite/$pendingInvite' : '/home';
  if (loc == '/browse') return '/find';
  if ((loc.startsWith('/profile') || loc == '/verify') && !isDentist) return '/home';
  return null;
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier(0);
  ref
    // Only what [redirectFor] reads. A refresh re-applies the current stack, so refreshing on every account change
    // undid the pop of a form that had just saved.
    ..listen(
      sessionProvider.select(
        (s) => (s.hasValue, s.value?.id, s.value?.isDentist, s.value?.deletionScheduledFor != null),
      ),
      (_, _) => refresh.value++,
    )
    ..onDispose(refresh.dispose);

  GoRoute r(String path, Widget Function(GoRouterState s) build) => GoRoute(path: path, builder: (_, s) => build(s));

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: refresh,
    redirect: (context, state) {
      final s = ref.read(sessionProvider);
      final n = ref.read(sessionProvider.notifier);
      return redirectFor(
        state.uri,
        restored: s.hasValue,
        signedIn: s.value != null,
        isDentist: s.value?.isDentist ?? false,
        pendingInvite: ref.read(pendingInviteProvider),
        expired: n.expired || n.notice != null, // Log in shows why
        deleting: s.value?.deletionScheduledFor != null,
      );
    },
    routes: [
      r('/splash', (_) => const SplashScreen()),
      r('/welcome', (_) => const WelcomeScreen()),
      r('/login', (_) => const LoginScreen()),
      r('/join', (_) => const JoinScreen()),
      r('/register', (_) => const RegisterScreen()),
      r('/register/dentist', (_) => const RegisterScreen(dentist: true)),
      r('/forgot', (_) => const ForgotScreen()),
      r('/invite/:token', (s) => InviteScreen(s.pathParameters['token']!)),
      r('/browse', (_) => const FindScreen(visitor: true)),
      r('/how', (_) => const HowScreen()),
      r(
        '/dentists/:id',
        (s) => PublicProfileScreen(
          s.pathParameters['id']!,
          searchId: s.uri.queryParameters['sid'],
          position: int.tryParse(s.uri.queryParameters['pos'] ?? ''),
        ),
      ),
      // Pushed over the shells (no dock).
      r(
        '/book/:id',
        (s) => BookScreen(
          s.pathParameters['id']!,
          rescheduleId: s.uri.queryParameters['appt'],
          clinicId: s.uri.queryParameters['clinic'],
          date: s.uri.queryParameters['date'],
          time: s.uri.queryParameters['time'],
        ),
      ),
      r('/account/keep', (_) => const KeepAccountScreen()),
      r('/account/edit', (_) => const EditDetailsScreen()),
      r('/assistant/tools/:tool', (s) => ToolScreen(s.pathParameters['tool']!)),
      r('/account/settings', (s) => AccountSettingsScreen(tab: s.uri.queryParameters['tab'])),
      r('/dentist/join', (_) => const BecomeDentistScreen()),
      r('/profile/registration', (_) => const RegistrationScreen()),
      r('/profile/about', (_) => const AboutEditor()),
      r('/profile/languages', (_) => const LanguagesEditor()),
      r('/profile/areas', (_) => const AreasEditor()),
      r('/profile/treatments', (_) => const TreatmentsEditor()),
      r('/profile/rows/:kind', (s) => RowsEditor(s.pathParameters['kind']!)),
      r('/record/:id', (s) => RecordScreen(s.pathParameters['id']!)),
      r('/edge', (_) => const EdgeScreen()),
      r('/edge/new', (s) => EdgeNewScreen(need: s.uri.queryParameters['need'])),
      r(
        '/edge/:ref',
        (s) => EdgeRequestScreen(s.pathParameters['ref']!, justSent: s.uri.queryParameters['new'] == '1'),
      ),
      r('/notifications', (_) => const NotificationsScreen()),
      r('/chats', (_) => const ChatsScreen()),
      r('/membership', (_) => const MembershipScreen()),
      r('/appointments/:id', (s) => AppointmentDetailScreen(s.pathParameters['id']!)),
      r('/pay/:order', (s) => CheckoutScreen(s.pathParameters['order']!)),
      r('/payments', (_) => const PaymentsScreen()),
      r('/payments/:id', (s) => ReceiptScreen(s.pathParameters['id']!)),
      r('/company', (_) => const CompanyScreen()),
      r('/chat/:id', (s) => ChatScreen(s.pathParameters['id']!)),
      // FMD Jobs pages, pushed over the shell (the website's /jobs/...). Fixed paths come before /jobs/:id.
      GoRoute(path: '/jobs/dentists', pageBuilder: (_, s) => jobPage(s, const JobsBoard('dentist'))),
      GoRoute(path: '/jobs/team', pageBuilder: (_, s) => jobPage(s, const JobsBoard('team'))),
      GoRoute(path: '/jobs/applications', pageBuilder: (_, s) => jobPage(s, const ApplicationsScreen())),
      GoRoute(path: '/jobs/career', pageBuilder: (_, s) => jobPage(s, const CareerScreen())),
      GoRoute(path: '/jobs/mine', pageBuilder: (_, s) => jobPage(s, const MyListingsScreen())),
      GoRoute(path: '/jobs/mine/:id', pageBuilder: (_, s) => jobPage(s, ApplicantsScreen(s.pathParameters['id']!))),
      GoRoute(
        path: '/jobs/new',
        pageBuilder: (_, s) => jobPage(s, PostJobScreen(editId: s.uri.queryParameters['edit'])),
      ),
      GoRoute(path: '/jobs/employers/:id', pageBuilder: (_, s) => jobPage(s, EmployerScreen(s.pathParameters['id']!))),
      GoRoute(path: '/jobs/:id', pageBuilder: (_, s) => jobPage(s, JobScreen(s.pathParameters['id']!))),
      StatefulShellRoute(
        navigatorContainerBuilder: (context, shell, children) => Consumer(
          builder: (context, ref, _) => TabSlider(
            current: shell.currentIndex,
            order: [for (final t in dockTabsFor(ref.watch(sessionProvider).value, demo: Config.full)) t.branch],
            onGo: (branch) => shell.goBranch(branch),
            children: children,
          ),
        ),
        builder: (context, state, shell) => Consumer(
          builder: (context, ref, _) => DockScaffold(
            shell: shell,
            tabs: dockTabsFor(ref.watch(sessionProvider).value, demo: Config.full),
          ),
        ),
        branches: [
          StatefulShellBranch(preload: Config.full, routes: [r('/home', (_) => const HomeScreen())]),
          StatefulShellBranch(preload: Config.full, routes: [r('/find', (_) => const FindScreen())]),
          StatefulShellBranch(preload: Config.demo, routes: [r('/profile', (_) => const MyProfileScreen())]),
          StatefulShellBranch(preload: Config.demo, routes: [r('/verify', (_) => const VerificationScreen())]),
          StatefulShellBranch(preload: Config.full, routes: [r('/account', (_) => const MeProfileScreen())]),
          StatefulShellBranch(preload: Config.full, routes: [r('/appointments', (_) => const AppointmentsScreen())]),
          StatefulShellBranch(preload: Config.full, routes: [r('/records', (_) => const RecordsScreen())]),
          StatefulShellBranch(preload: Config.full, routes: [r('/explore', (_) => const ExploreScreen())]),
          StatefulShellBranch(preload: Config.full, routes: [r('/assistant', (_) => const AssistantScreen())]),
          StatefulShellBranch(preload: Config.full, routes: [r('/jobs', (_) => const JobsScreen())]),
        ],
      ),
    ],
  );
});
