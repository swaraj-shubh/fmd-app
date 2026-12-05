import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../features/account/ui/account_screen.dart';
import '../features/account/ui/me_profile_screen.dart';
import '../features/account/ui/edit_details_screen.dart';
import '../features/assistant/assistant_screen.dart';
import '../features/assistant/tools_screens.dart';
import '../features/auth/ui/auth_screens.dart';
import '../features/booking/ui/appointments_screen.dart';
import '../features/booking/ui/book_screen.dart';
import '../features/clinic/ui/clinic_screens.dart';
import '../features/business/clinic_money_screens.dart';
import '../features/business/company_screen.dart';
import '../features/business/jobs_screen.dart';
import '../features/business/membership_screen.dart';
import '../features/business/scholar_screens.dart';
import '../features/chat/chat_screens.dart';
import '../features/clinic_ops/ui/ops_screens.dart';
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
import '../features/records/ui/clinic_shared_screen.dart';
import '../features/records/ui/record_screen.dart';
import '../features/records/ui/records_screen.dart';
import '../features/invite/ui/invite_screen.dart';
import '../features/verification/ui/verification_screen.dart';
import '../shells/dock.dart';
import 'config.dart';
import 'splash.dart';

const _authPaths = {'/welcome', '/login', '/join', '/register', '/register/dentist', '/forgot'};
const _clinicTabs = {
  '/clinic/home',
  '/clinic/staff',
  '/clinic/settings',
  '/clinic/calendar',
  '/clinic/patients',
  '/clinic/tasks',
};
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
  String? clinic,
  bool expired = false,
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
          clinic: clinic,
        ) ??
        target;
  }
  // A session the server ended goes to Log in, which says why.
  if (!signedIn) return _isPublic(loc) ? null : (expired ? '/login' : '/welcome');
  if (_authPaths.contains(loc)) return pendingInvite != null ? '/invite/$pendingInvite' : '/home';
  if (loc == '/browse') return '/find';
  if ((loc.startsWith('/profile') || loc == '/verify') && !isDentist) return '/home';
  // Clinic OS tabs need a chosen workspace; the gate picks one (or asks).
  if (_clinicTabs.contains(loc) && clinic == null) return '/clinic';
  return null;
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier(0);
  ref
    ..listen(sessionProvider, (_, _) => refresh.value++)
    ..listen(activeClinicProvider, (_, _) => refresh.value++)
    ..onDispose(refresh.dispose);

  GoRoute r(String path, Widget Function(GoRouterState s) build) => GoRoute(path: path, builder: (_, s) => build(s));

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: refresh,
    redirect: (context, state) {
      final s = ref.read(sessionProvider);
      return redirectFor(
        state.uri,
        restored: s.hasValue,
        signedIn: s.value != null,
        isDentist: s.value?.isDentist ?? false,
        pendingInvite: ref.read(pendingInviteProvider),
        clinic: ref.read(activeClinicProvider),
        expired: ref.read(sessionProvider.notifier).expired,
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
      r('/book/:id', (s) => BookScreen(s.pathParameters['id']!, rescheduleId: s.uri.queryParameters['appt'])),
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
      r('/clinic', (_) => const ClinicGate()),
      r('/record/:id', (s) => RecordScreen(s.pathParameters['id']!)),
      r('/clinic-shared', (_) => const ClinicSharedScreen()),
      r('/notifications', (_) => const NotificationsScreen()),
      r('/chats', (_) => const ChatsScreen()),
      r('/jobs', (_) => const JobsScreen()),
      r('/membership', (_) => const MembershipScreen()),
      r('/scholar', (_) => const ScholarScreen()),
      r('/scholar/:id', (s) => ScholarTopicScreen(s.pathParameters['id']!)),
      r('/company', (_) => const CompanyScreen()),
      r('/clinic-billing', (_) => const BillingScreen()),
      r('/clinic-reports', (_) => const ReportsScreen()),
      r('/suppliers', (_) => const SuppliersScreen()),
      r('/chat/:id', (s) => ChatScreen(s.pathParameters['id']!)),
      r('/clinic-patient/:id', (s) => PatientScreen(s.pathParameters['id']!)),
      r('/clinic/email', (_) => const ClinicEmailGate()),
      r('/clinic/register', (_) => const RegisterClinicScreen()),
      r('/clinic/choose', (_) => const ChooseWorkspaceScreen()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => Consumer(
          builder: (context, ref, _) {
            final dentist = ref.watch(sessionProvider).value?.isDentist ?? false;
            return DockScaffold(
              shell: shell,
              tabs: [
                const DockTab('home', 'Home', 0),
                const DockTab('search', 'Find', 1),
                // The website's phone tabs (demo): Explore and FMD AI. Visits, Records, and a dentist's profile and
                // verification are reached from Home.
                if (Config.demo) const DockTab('compass', 'Explore', 7),
                if (Config.demo) const DockTab('spark', 'FMD AI', 8),
                if (!Config.demo && dentist) const DockTab('tooth', 'Profile', 2),
                if (!Config.demo && dentist) const DockTab('shield', 'Verify', 3),
                const DockTab('user', 'Me', 4),
              ],
            );
          },
        ),
        branches: [
          StatefulShellBranch(routes: [r('/home', (_) => const HomeScreen())]),
          StatefulShellBranch(routes: [r('/find', (_) => const FindScreen())]),
          StatefulShellBranch(routes: [r('/profile', (_) => const MyProfileScreen())]),
          StatefulShellBranch(routes: [r('/verify', (_) => const VerificationScreen())]),
          StatefulShellBranch(routes: [r('/account', (_) => const MeProfileScreen())]),
          StatefulShellBranch(routes: [r('/appointments', (_) => const AppointmentsScreen())]),
          StatefulShellBranch(routes: [r('/records', (_) => const RecordsScreen())]),
          StatefulShellBranch(routes: [r('/explore', (_) => const ExploreScreen())]),
          StatefulShellBranch(routes: [r('/assistant', (_) => const AssistantScreen())]),
        ],
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => ClinicShell(
          child: DockScaffold(
            shell: shell,
            tabs: const [
              DockTab('home', 'Today', 0),
              if (Config.demo) DockTab('cal', 'Calendar', 3),
              if (Config.demo) DockTab('users', 'Patients', 4),
              if (Config.demo) DockTab('check', 'Tasks', 5),
              // Phase 3 fills the dock; Staff stays reachable from Home.
              if (!Config.demo) DockTab('users', 'Staff', 1),
              DockTab('gear', 'Settings', 2),
            ],
          ),
        ),
        branches: [
          StatefulShellBranch(routes: [r('/clinic/home', (_) => const ClinicHomeScreen())]),
          StatefulShellBranch(routes: [r('/clinic/staff', (_) => const StaffScreen())]),
          StatefulShellBranch(routes: [r('/clinic/settings', (_) => const ClinicSettingsScreen())]),
          StatefulShellBranch(routes: [r('/clinic/calendar', (_) => const CalendarScreen())]),
          StatefulShellBranch(routes: [r('/clinic/patients', (_) => const PatientsScreen())]),
          StatefulShellBranch(routes: [r('/clinic/tasks', (_) => const TasksScreen())]),
        ],
      ),
    ],
  );
});
