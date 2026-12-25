import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/io.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import 'app/config.dart';
import 'app/router.dart';
import 'app/theme/tokens.dart';
import 'core/api/api_client.dart';
import 'core/api/api_error.dart';
import 'core/api/demo/demo_backend.dart';
import 'core/api/demo/demo_data.dart';
import 'core/api/user_agent.dart';
import 'core/state.dart';
import 'features/notifications/data/alerts_host.dart';
import 'core/storage/secure_cookie_storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]); // phone app: portrait only
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: T.bg),
  );
  final api = ApiClient(
    adapter: Config.demo
        ? await demoBackend()
        : (Config.full ? UnionBackend(IOHttpClientAdapter(), await demoBackend()) : null),
    baseUrl: Config.apiBase,
    jar: PersistCookieJar(storage: SecureCookieStorage(), persistSession: true),
    userAgent: await buildUserAgent(),
    gateUser: Config.gateUser,
    gatePassword: Config.gatePassword,
    origin: Config.origin,
  );
  runApp(ProviderScope(retry: retryLoad, overrides: [apiProvider.overrideWithValue(api)], child: const FmdApp()));
}

/// The demo backend, its state kept in secure storage between launches.
Future<DemoBackend> demoBackend() async {
  const storage = FlutterSecureStorage();
  final data = await DemoData.load(rootBundle.loadString);
  final db = await DemoDb.open(
    data,
    read: () => storage.read(key: demoStateKey),
    write: (json) => storage.write(key: demoStateKey, value: json),
  );
  return DemoBackend(data, db, asset: (path) async => (await rootBundle.load(path)).buffer.asUint8List());
}

class FmdApp extends ConsumerWidget {
  const FmdApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
    title: 'FMD',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    // iPhone feel: content rubber-bands at the ends instead of the Android glow.
    scrollBehavior: const MaterialScrollBehavior().copyWith(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
    ),
    builder: (context, child) => AlertsHost(child: child ?? const SizedBox.shrink()),
    routerConfig: ref.watch(routerProvider),
  );
}
