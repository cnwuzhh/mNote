import 'dart:async';
import 'dart:io';

import 'package:args/args.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_sharing_intent/flutter_sharing_intent.dart';
import 'package:flutter_sharing_intent/model/sharing_file.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyxsdk_pen/onyxsdk_pen.dart';
import 'package:path/path.dart' as p;
import 'package:path_to_regexp/path_to_regexp.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:printing/printing.dart';
import 'package:saber/components/canvas/pencil_shader.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/nextcloud/nc_http_overrides.dart';
import 'package:saber/data/nextcloud/saber_syncer.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/sentry/sentry_init.dart';
import 'package:saber/data/tools/stroke_properties.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/mnote/net/net.dart';
import 'package:saber/mnote/store/saber_store_sync.dart';
import 'package:saber/mnote/store/study_store.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:saber/pages/home/home.dart';
import 'package:saber/pages/logs.dart';
import 'package:saber/pages/user/login.dart';
import 'package:window_manager/window_manager.dart';
import 'package:worker_manager/worker_manager.dart';
import 'package:workmanager/workmanager.dart';
import 'package:yaru/yaru.dart';

Future<void> main(List<String> args) async {
  /// To set the flavor config e.g. for the Play Store, use:
  /// flutter build \
  ///   --dart-define=FLAVOR="Google Play" \
  ///   --dart-define=APP_STORE="Google Play" \
  ///   --dart-define=UPDATE_CHECK="false"
  FlavorConfig.setupFromEnvironment();

  await initSentry(() => appRunner(args));
}

Future<void> appRunner(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  final parser = ArgParser()..addFlag('verbose', abbr: 'v', negatable: false);
  final parsedArgs = parser.parse(args);

  Logger.root.level = (kDebugMode || parsedArgs.flag('verbose'))
      ? Level.INFO
      : Level.WARNING;
  Logger.root.onRecord.listen((record) {
    logsHistory.add(record);

    if (!isSentryEnabled) {
      // ignore: avoid_print
      print('${record.level.name}: ${record.loggerName}: ${record.message}');
    }
  });

  // For some reason, logging errors breaks hot reload while debugging.
  if (!kDebugMode && !isSentryEnabled) {
    final errorLogger = Logger('ErrorLogger');
    FlutterError.onError = (details) {
      errorLogger.severe(
        details.exceptionAsString(),
        details.exception,
        details.stack,
      );
      FlutterError.presentError(details);
    };
    PlatformDispatcher.instance.onError = (error, stackTrace) {
      errorLogger.severe(error, stackTrace);
      // Returns false in debug mode so the error is printed to stderr
      return !kDebugMode;
    };
  }

  StrokeOptionsExtension.setDefaults();
  Stows.markAsOnMainIsolate();

  await Future.wait([
    stows.customDataDir.waitUntilRead().then((_) => FileManager.init()),
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS)
      windowManager.ensureInitialized(),
    workerManager.init(
      // Fewer isolates in debug mode to avoid slowing down hot reload
      isolatesCount: kDebugMode ? 1 : 2,
    ),
    if (DynamicMaterialApp.useYaruTitlebar)
      YaruWindowTitleBar.ensureInitialized(),
    stows.locale.waitUntilRead(),
    stows.mnoteProxyMode.waitUntilRead(),
    stows.mnoteClockStyle.waitUntilRead(),
    stows.mnoteClockSlot.waitUntilRead(),
    stows.mnoteClockVisible.waitUntilRead(),
    stows.mnoteRecentSearches.waitUntilRead(),
    stows.mnoteUpdateMode.waitUntilRead(),
    stows.mnoteUpdateLastCheck.waitUntilRead(),
    stows.mnoteProxyManual.waitUntilRead(),
    stows.url.waitUntilRead(),
    stows.allowInsecureConnections.waitUntilRead(),
    PencilShader.init(),
    Printing.info().then((info) {
      Editor.canRasterPdf = info.canRaster;
    }),
    OnyxSdkPenArea.init(),
  ]);

  // mNote on desktop: the reading layout is designed for 1280×800, so keep
  // the window from getting so small that the toolbars overlap.
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    await windowManager.setMinimumSize(const Size(1024, 700));
    await windowManager.setTitle('mNote');
  }

  setLocale();
  stows.locale.addListener(setLocale);
  stows.customDataDir.addListener(FileManager.migrateDataDir);
  pdfrxFlutterInitialize();

  // mNote study sets live in the synced data folder (hidden .mnote) so
  // Nextcloud sync carries them; uploads/downloads go through Saber's syncer.
  StudyStore.syncedRoot = () =>
      Directory('${FileManager.documentsDirectory}/.mnote');
  StudyStore.sync = SaberStoreSync();

  // mNote network: one proxy policy for every HTTP client (设置 → 网络代理).
  Net.mode = () =>
      ProxyMode.values[stows.mnoteProxyMode.value.clamp(
        0,
        ProxyMode.values.length - 1,
      )];
  Net.manualProxy = () => Net.normalizeManual(stows.mnoteProxyManual.value);
  stows.mnoteProxyMode.addListener(Net.reset);
  stows.mnoteProxyManual.addListener(Net.reset);
  if (stows.url.value.isNotEmpty)
    unawaited(Net.ready(Uri.parse(stows.url.value)));

  LicenseRegistry.addLicense(() async* {
    for (final licenseFile in const [
      'assets/google_fonts/Atkinson_Hyperlegible_Next/OFL.txt',
      'assets/google_fonts/Dekko/OFL.txt',
      'assets/google_fonts/Fira_Mono/OFL.txt',
      'assets/google_fonts/Neucha/OFL.txt',
    ]) {
      final license = await rootBundle.loadString(licenseFile);
      yield LicenseEntryWithLineBreaks(const ['google_fonts'], license);
    }
    // mNote offline dictionaries.
    yield LicenseEntryWithLineBreaks(const [
      'DSEG（阅读时钟字体）',
    ], await rootBundle.loadString('assets/fonts/dseg/DSEG-LICENSE.txt'));
    yield LicenseEntryWithLineBreaks(
      const ['ECDICT（英汉词典数据）'],
      'ECDICT — https://github.com/skywind3000/ECDICT\n\n${await rootBundle.loadString('assets/dict/LICENSE-ECDICT.txt')}',
    );
    yield const LicenseEntryWithLineBreaks(
      ['JMdict（日语词典数据）'],
      'This application uses the JMdict dictionary files. These files are the property of the Electronic Dictionary Research and Development Group (EDRDG), and are used in conformance with the Group\'s licence: Creative Commons Attribution-ShareAlike 4.0 International (CC BY-SA 4.0). https://www.edrdg.org/edrdg/licence.html\n\nConverted by jmdict-simplified (https://github.com/scriptin/jmdict-simplified). mNote\'s trimmed version (assets/dict/ja_zh.*) is likewise available under CC BY-SA 4.0.',
    );
    yield const LicenseEntryWithLineBreaks(
      ['维基词典（日语词条的中文释义）'],
      'Chinese meanings of Japanese words come from the Chinese Wiktionary (https://zh.wiktionary.org), extracted by kaikki.org / wiktextract, under Creative Commons Attribution-ShareAlike 4.0 (CC BY-SA 4.0). mNote converted them to Simplified Chinese and cleaned them; the result is likewise available under CC BY-SA 4.0.',
    );
  });

  HttpOverrides.global = NcHttpOverrides();
  runApp(SentryWidget(child: TranslationProvider(child: const App())));
  startSyncAfterLoaded();
  setupBackgroundSync();
}

void startSyncAfterLoaded() async {
  await stows.username.waitUntilRead();
  await stows.encPassword.waitUntilRead();

  stows.username.removeListener(startSyncAfterLoaded);
  stows.encPassword.removeListener(startSyncAfterLoaded);
  if (!stows.loggedIn) {
    // try again when logged in
    stows.username.addListener(startSyncAfterLoaded);
    stows.encPassword.addListener(startSyncAfterLoaded);
    return;
  }

  // wait for other prefs to load
  await Future.delayed(const Duration(milliseconds: 100));

  // start syncing
  syncer.downloader.refresh();
  syncer.uploader.refresh();
}

void setLocale() {
  if (stows.locale.value.isNotEmpty &&
      AppLocaleUtils.supportedLocalesRaw.contains(stows.locale.value)) {
    LocaleSettings.setLocaleRaw(stows.locale.value);
  } else {
    LocaleSettings.useDeviceLocale();
  }
}

void setupBackgroundSync() {
  if (!Platform.isAndroid && !Platform.isIOS) return;
  if (!stows.syncInBackground.loaded) {
    return stows.syncInBackground.addListener(setupBackgroundSync);
  } else {
    stows.syncInBackground.removeListener(setupBackgroundSync);
  }
  if (!stows.syncInBackground.value) return;

  Workmanager().initialize(doBackgroundSync);
  const uniqueName = 'background-sync';
  const initialDelay = Duration(hours: 12);
  final constraints = Constraints(
    networkType: NetworkType.unmetered,
    requiresBatteryNotLow: true,
    requiresCharging: false,
    requiresDeviceIdle: true,
    requiresStorageNotLow: true,
  );

  if (Platform.isAndroid)
    Workmanager().registerPeriodicTask(
      uniqueName,
      uniqueName,
      frequency: initialDelay,
      initialDelay: initialDelay,
      constraints: constraints,
    );
  else if (Platform.isIOS)
    Workmanager().registerOneOffTask(
      uniqueName,
      uniqueName,
      initialDelay: initialDelay,
      constraints: constraints,
    );
}

@pragma('vm:entry-point')
void doBackgroundSync() {
  Workmanager().executeTask((_, _) async {
    FlavorConfig.setupFromEnvironment();
    StrokeOptionsExtension.setDefaults();
    Editor.canRasterPdf = false;

    await Future.wait([
      FileManager.init(),
      workerManager.init(
        // Fewer isolates in debug mode to avoid slowing down hot reload
        isolatesCount: kDebugMode ? 1 : 2,
      ),
      stows.url.waitUntilRead(),
      stows.allowInsecureConnections.waitUntilRead(),
    ]);

    /// Only sync a few files to avoid using too much data/battery
    const maxFilesSynced = 10;
    var filesSynced = 0;
    final completer = Completer<bool>();
    late final StreamSubscription<SaberSyncFile> transferSubscription;
    void transferListener([_]) {
      filesSynced++;
      if (filesSynced >= maxFilesSynced ||
          syncer.downloader.numPending <= 0 ||
          completer.isCompleted) {
        transferSubscription.cancel();
        if (!completer.isCompleted) completer.complete(filesSynced > 0);
      }
    }

    transferSubscription = syncer.downloader.transferStream.listen(
      transferListener,
    );
    return completer.future;
  });
}

class const App({super.key}) extends StatefulWidget {
  static final log = Logger('App');

  static String initialLocation = pathToFunction(RoutePaths.home)({
    'subpage': HomePage.studySetsSubpage,
  });
  static final _router = GoRouter(
    initialLocation: initialLocation,
    routes: <GoRoute>[
      GoRoute(path: '/', redirect: (context, state) => initialLocation),
      GoRoute(
        path: RoutePaths.home,
        builder: (context, state) => HomePage(
          subpage: state.pathParameters['subpage'] ?? HomePage.recentSubpage,
          path: state.uri.queryParameters['path'],
        ),
      ),
      GoRoute(
        path: RoutePaths.edit,
        builder: (context, state) => Editor(
          path: state.uri.queryParameters['path'],
          pdfPath: state.uri.queryParameters['pdfPath'],
        ),
      ),
      GoRoute(
        path: RoutePaths.login,
        builder: (context, state) => const NcLoginPage(),
      ),
      GoRoute(path: '/profile', redirect: (context, state) => RoutePaths.login),
      GoRoute(
        path: RoutePaths.logs,
        builder: (context, state) => const LogsPage(),
      ),
    ],
  );

  static void openFile(SharedFile file) async {
    final filePath = file.value;
    if (file.type != SharedMediaType.FILE || filePath == null) return;
    log.info('Opening file: (${file.type}) $filePath');

    var extension = p.extension(filePath);
    if (extension.isEmpty) {
      extension = '.sbn2';
    }

    if (extension == '.sbn' || extension == '.sbn2' || extension == '.sba') {
      final path = await FileManager.importFile(
        filePath,
        null,
        extension: extension,
      );
      if (path == null) return;

      // allow file to finish writing
      await Future.delayed(const Duration(milliseconds: 100));

      _router.push(RoutePaths.editFilePath(path));
    } else if (extension == '.pdf' && Editor.canRasterPdf) {
      final fileNameWithoutExtension = p.basenameWithoutExtension(filePath);
      final sbnFilePath = await FileManager.suffixFilePathToMakeItUnique(
        '/$fileNameWithoutExtension',
      );
      _router.push(RoutePaths.editImportPdf(sbnFilePath, filePath));
    } else {
      log.warning('openFile: Unsupported file type: $extension');
    }
  }

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  StreamSubscription? _intentDataStreamSubscription;

  @override
  void initState() {
    setupSharingIntent();
    super.initState();
  }

  void setupSharingIntent() {
    if (Platform.isAndroid || Platform.isIOS) {
      // for files opened while the app is closed
      FlutterSharingIntent.instance.getInitialSharing().then((
        List<SharedFile> files,
      ) {
        for (final file in files) {
          App.openFile(file);
        }
      });

      // for files opened while the app is open
      final stream = FlutterSharingIntent.instance.getMediaStream();
      _intentDataStreamSubscription = stream.listen((List<SharedFile> files) {
        for (final file in files) {
          App.openFile(file);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return DynamicMaterialApp(title: 'mNote', router: App._router);
  }

  @override
  void dispose() {
    _intentDataStreamSubscription?.cancel();
    super.dispose();
  }
}
