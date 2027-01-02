import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:qr/qr.dart' as qr;
import 'package:image/image.dart' as img;

import 'core/business_store.dart';
import 'ui/workspace_actions.dart';
import 'ui/fields_dialog.dart';
import 'ui/collections_page.dart';
import 'core/workspace_search.dart';
import 'ui/workspace_search_delegate.dart';
import 'core/app_providers.dart';
import 'core/workspace_repository.dart';
import 'core/domain_repositories.dart';
import 'core/accounting_period.dart';
import 'core/audit_changes.dart';
import 'core/access.dart';
import 'core/contact_history.dart';
import 'core/collections.dart';
import 'core/crm.dart';
import 'core/contact_balances.dart';
import 'core/credit_limits.dart';
import 'core/interest_calculations.dart';
import 'core/foreign_exchange.dart';
import 'core/foreign_exchange_revaluation.dart';
import 'core/catalog_safety.dart';
import 'core/security.dart';
import 'core/scenarios.dart';
import 'core/transactions.dart';
import 'core/insights.dart';
import 'core/whatsapp.dart';
import 'core/whatsapp_messages.dart';
import 'core/whatsapp_queue.dart';
import 'core/ai_analytics.dart';
import 'core/invoice_pdf.dart';
import 'core/quotation_pdf.dart';
import 'core/quotation_share.dart';
import 'core/quotation_conversion.dart';
import 'core/proformas.dart';
import 'core/pricing.dart';
import 'core/cheque_printing.dart';
import 'core/einvoice.dart';
import 'core/ewaybill.dart';
import 'core/ewaybill_response.dart';
import 'core/spreadsheet_import.dart';
import 'core/tally_xml_import.dart';
import 'core/tally_voucher_import.dart';
import 'core/tally_invoice_replay.dart';
import 'core/tally_payment_replay.dart';
import 'core/tally_return_replay.dart';
import 'core/tally_stock_replay.dart';
import 'core/tally_stock_journal_replay.dart';
import 'core/tally_live_import.dart';
import 'core/tally_odbc.dart';
import 'core/reminder_schedule.dart';
import 'core/accounting.dart';
import 'core/budgets.dart';
import 'core/bank_reconciliation.dart';
import 'core/orders.dart';
import 'core/quotations.dart';
import 'ui/quotation_page.dart';
import 'ui/proforma_page.dart';
import 'ui/pricing_page.dart';
import 'core/report_export.dart';
import 'core/column_mapping.dart';
import 'core/opening_balances.dart';
import 'core/gst_reports.dart';
import 'core/gstr1_workpapers.dart';
import 'core/gstr1_offline_csv.dart';
import 'core/gstr3b_workpapers.dart';
import 'core/gstr3b_offline_utility.dart';
import 'core/ecommerce_operator_supplies.dart';
import 'core/gst_reconciliation.dart';
import 'core/gst_registrations.dart';
import 'core/gst_treatment.dart';
import 'core/financial_reports.dart';
import 'core/sync.dart';
import 'core/qr_scan.dart';
import 'core/irp_response.dart';
import 'core/portable_paths.dart';
import 'core/windows_external_drive.dart';
import 'core/onboarding.dart';

part 'ui/auth_screens.dart';
part 'ui/workspace_pages.dart';

void main() => runApp(const ProviderScope(child: LedgerLeafApp()));

const ink = Color(0xFF263A35);
const green = Color(0xFF397565);
const canvas = Color(0xFFF5F7F4);
const line = Color(0xFFE5EAE5);
const muted = Color(0xFF718078);
const secureStorage = FlutterSecureStorage();
String activeCurrency = 'INR';

class LedgerLeafApp extends StatelessWidget {
  const LedgerLeafApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Aangan Business',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      fontFamily: 'Segoe UI',
      scaffoldBackgroundColor: canvas,
      colorScheme: ColorScheme.fromSeed(seedColor: green, surface: canvas),
      appBarTheme: const AppBarTheme(
        backgroundColor: canvas,
        foregroundColor: ink,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: line),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
      ),
    ),
    home: const AppHome(),
  );
}

class AppHome extends ConsumerStatefulWidget {
  const AppHome({super.key});
  @override
  ConsumerState<AppHome> createState() => _AppHomeState();
}

class _AppHomeState extends ConsumerState<AppHome> {
  WorkspaceRepository? get workspace =>
      ref.read(activeWorkspaceRepositoryProvider);
  set workspace(WorkspaceRepository? value) =>
      ref.read(activeWorkspaceRepositoryProvider.notifier).replace(value);

  Map<String, dynamic> get data => ref.read(workspaceDataProvider);
  set data(Map<String, dynamic> value) {
    ref.read(workspaceDataProvider.notifier).replace(value);
    final business = value['business'];
    if (business is Map) {
      businessName = '${business['name'] ?? 'Your business'}';
      activeCurrency = '${business['currency'] ?? 'INR'}';
    }
  }

  bool ready = false;
  bool workspaceOpen = false;
  bool needsFirstUser = false;
  bool installedKeyUnavailable = false;
  Map<String, dynamic> currentUser = {};
  bool portableUnlock = false;
  String portablePath = '';
  bool loading = true;
  String error = '';
  int page = 0;
  String businessName = 'Your business';
  Timer? _lockTimer;
  Timer? _reminderTimer;
  Timer? _syncTimer;
  bool _whatsAppSchedulerAuthorized = false;
  LocalSyncServer? _syncServer;
  bool _syncBusy = false;
  bool _quotationBusy = false;
  bool _proformaBusy = false;
  bool _pricingBusy = false;
  bool _crmBusy = false;
  bool _collectionBusy = false;
  final LoginAttemptLimiter _loginAttempts = LoginAttemptLimiter();

  String _loginWaitMessage(Duration wait) {
    final seconds = (wait.inMilliseconds + 999) ~/ 1000;
    return 'Too many sign-in attempts. Try again in $seconds seconds.';
  }

  Future<void> _persistInstalledLoginAttempts({required bool clear}) async {
    try {
      final setup = await secureStorage.read(key: 'aangan.setup');
      if (setup == null) return;
      final config = jsonDecode(setup) as Map<String, dynamic>;
      if (config['mode'] != 'Installed') return;
      if (clear) {
        await secureStorage.delete(key: 'aangan.loginAttempts');
      } else {
        await secureStorage.write(
          key: 'aangan.loginAttempts',
          value: jsonEncode(_loginAttempts.toJson()),
        );
      }
    } catch (_) {
      // The in-memory limiter remains active if OS secure storage is
      // temporarily unavailable; workspace encryption remains unaffected.
    }
  }

  Future<void> _restorePortableLoginAttempts(String path) async {
    _loginAttempts.reset();
    try {
      final saved = await PortableLoginAttemptStore(Directory(path)).read();
      if (saved != null) _loginAttempts.restore(saved, DateTime.now());
    } catch (_) {
      // The encrypted workspace password remains the authentication boundary.
      // A damaged optional backoff sidecar must not make a valid workspace
      // permanently inaccessible.
      _loginAttempts.reset();
    }
  }

  Future<void> _persistPortableLoginAttempts({required bool clear}) async {
    if (portablePath.isEmpty) return;
    await _requireExternalPortablePath(portablePath);
    final store = PortableLoginAttemptStore(Directory(portablePath));
    if (clear) {
      await store.clear();
    } else {
      await store.write(_loginAttempts.toJson());
    }
  }

  static const sections = [
    ('Overview', Icons.space_dashboard_outlined),
    ('Sales', Icons.receipt_long_outlined),
    ('Purchases', Icons.shopping_bag_outlined),
    ('Products', Icons.inventory_2_outlined),
    ('People', Icons.people_alt_outlined),
    ('Payments', Icons.payments_outlined),
    ('Expenses', Icons.request_quote_outlined),
    ('Reports', Icons.insights_outlined),
    ('Settings', Icons.tune_outlined),
    ('Orders', Icons.assignment_outlined),
    ('Quotations', Icons.request_quote_outlined),
    ('Proforma invoices', Icons.description_outlined),
    ('Pricing', Icons.sell_outlined),
    ('Collections', Icons.account_balance_wallet_outlined),
  ];

  @override
  void initState() {
    super.initState();
    _restore();
  }

  @override
  void dispose() {
    _lockTimer?.cancel();
    _reminderTimer?.cancel();
    _syncTimer?.cancel();
    unawaited(_syncServer?.close() ?? Future<void>.value());
    super.dispose();
  }

  Future<void> _restore() async {
    try {
      final setup = await secureStorage.read(key: 'aangan.setup');
      if (setup != null) {
        final cfg = jsonDecode(setup) as Map<String, dynamic>;
        if (cfg['mode'] == 'Installed') {
          final savedLimiter = await secureStorage.read(
            key: 'aangan.loginAttempts',
          );
          if (savedLimiter != null) {
            try {
              _loginAttempts.restore(
                (jsonDecode(savedLimiter) as Map).cast<String, dynamic>(),
                DateTime.now(),
              );
            } catch (_) {
              await secureStorage.delete(key: 'aangan.loginAttempts');
            }
          }
        }
        final path = cfg['mode'] == 'Portable'
            ? cfg['path'] as String
            : (await getApplicationSupportDirectory()).path;
        if (cfg['mode'] == 'Portable') {
          await _requireExternalPortablePath(path);
          await _restorePortableLoginAttempts(path);
        }
        final secret = await secureStorage.read(key: 'aangan.key');
        if (cfg['mode'] == 'Portable' && secret == null) {
          portablePath = path;
          portableUnlock = true;
        } else if (cfg['mode'] == 'Installed' && secret == null) {
          final encryptedFile = File(
            '$path${Platform.pathSeparator}business.enc',
          );
          if (await encryptedFile.exists()) installedKeyUnavailable = true;
        } else if (secret != null && path.isNotEmpty) {
          // Keep the installed workspace encrypted until a user enters their
          // login. The key is retrieved and the data loaded in _login().
          workspaceOpen = true;
          needsFirstUser = false;
        }
      } else {
        final discovered = await _discoverPortableWorkspace();
        if (discovered != null) {
          portablePath = discovered;
          portableUnlock = true;
        }
      }
    } catch (e) {
      error = 'Could not open business data: $e';
    }
    if (mounted) setState(() => loading = false);
  }

  Future<String?> _discoverPortableWorkspace() async {
    // Portable mode deliberately keeps no path or key on the host. Look for
    // the encrypted workspace at each mounted drive root and one folder deep.
    for (var code = 68; code <= 90; code++) {
      final root = Directory('${String.fromCharCode(code)}:\\');
      try {
        if (!await root.exists()) continue;
        if (await File('${root.path}business.enc').exists()) return root.path;
        await for (final entity in root.list(followLinks: false)) {
          if (entity is Directory &&
              await File('${entity.path}${Platform.pathSeparator}business.enc')
                  .exists()) {
            return entity.path;
          }
        }
      } catch (_) {
        // Drives without permissions or removable media that disconnect during
        // discovery are skipped; the user can still open the folder manually.
      }
    }
    return null;
  }

  Future<void> _requireExternalPortablePath(String path) async {
    if (!await isExternalWindowsStoragePath(path)) {
      throw const FormatException(
        'Portable mode needs a removable or USB-connected external drive. Internal drives and unrecognized volumes are not accepted.',
      );
    }
    final hostAppData = await getApplicationSupportDirectory();
    if (await isPortableWorkspaceOnHostVolume(
      workspacePath: path,
      hostAppDataPath: hostAppData.path,
    )) {
      throw const FormatException(
        'Portable mode must use a drive separate from this PC’s app-data drive. Choose an external drive or open a workspace on one.',
      );
    }
  }

  Map<String, dynamic> _normalize(Map<String, dynamic> value) {
    for (final key in [
      'users',
      'products',
      'contacts',
      'sales',
      'purchases',
      'orders',
      'quotations',
      'proformas',
      'priceLists',
      'customerPrices',
      'customerPriceListAssignments',
      'collectionPromises',
      'expenses',
      'payments',
      'interestCharges',
      'interestLedgerCharges',
      'audit',
      'stockMovements',
      'journals',
      'returns',
      'bankStatementRows',
      'costCategories',
      'costCenters',
      'budgets',
      'scenarios',
      'scenarioVouchers',
      'settings',
      'whatsappQueue',
      'chartOfAccounts',
      'gst2bRecords',
      'ewayBills',
      'irnResponses',
      'ecommerceOperatorSupplies',
      'syncPeers',
    ]) {
      value.putIfAbsent(key, () => <dynamic>[]);
    }
    return value;
  }

  bool _removeLegacyCloudAiSettings(Map<String, dynamic> value) {
    final settings = value['settings'];
    if (settings is! Map || !settings.containsKey('ai')) return false;
    settings.remove('ai');
    final audit = value['audit'] as List? ?? <dynamic>[];
    value['audit'] = audit;
    audit.insert(0, {
      'action': 'Offline AI enabled',
      'detail': 'Removed saved cloud AI connection settings and API key.',
      'changes': ['Removed the legacy cloud AI connection setting.'],
      'at': DateTime.now().toIso8601String(),
      'user': 'System',
    });
    return true;
  }

  void _loadedWorkspace() {
    workspaceOpen = true;
    needsFirstUser = (data['users'] as List).isEmpty;
    if (!needsFirstUser) ready = false;
  }

  bool _can(String permission) {
    final overrides =
        (data['settings'] as Map?)?['rolePermissionOverrides'] is Map
        ? Map<String, dynamic>.from(
            ((data['settings'] as Map)['rolePermissionOverrides'] as Map).map(
              (key, value) => MapEntry('$key', value),
            ),
          )
        : null;
    final role = currentUser['role']?.toString() ?? '';
    if (permission == 'orders') {
      return canRole(role, 'sales', overrides: overrides) ||
          canRole(role, 'purchases', overrides: overrides);
    }
    return canRole(role, permission, overrides: overrides);
  }

  String _pagePermission(int index) => switch (index) {
    1 => 'sales',
    2 => 'purchases',
    3 => 'products',
    4 => 'contacts',
    5 => 'payments',
    6 => 'expenses',
    7 => 'reports',
    8 => 'settings',
    9 => 'orders',
    10 => 'sales',
    11 => 'sales',
    12 => 'settings',
    13 => 'reports',
    _ => 'dashboard',
  };

  Future<void> _unlockWithUser(Map<String, dynamic> user) async {
    currentUser = user;
    final recovered = _draft();
    final interruptedCount = recoverInterruptedWhatsAppSends(
      recovered['whatsappQueue'] as List? ?? const [],
    );
    if (interruptedCount > 0) {
      await _commit(
        recovered,
        action: 'WhatsApp messages need review',
        detail:
            '$interruptedCount interrupted sends · check status before retrying',
      );
    }
    ready = true;
    _whatsAppSchedulerAuthorized = true;
    _resetLockTimer();
    _startReminderScheduler();
    _startSyncScheduler();
    if (mounted) setState(() {});
  }

  void _resetLockTimer() {
    _lockTimer?.cancel();
    if (ready) {
      final settings = data['settings'] as Map? ?? const {};
      final timeout =
          int.tryParse('${settings['autoLockMinutes'] ?? 10}') ?? 10;
      _lockTimer = Timer(Duration(minutes: timeout.clamp(1, 60)), () {
        unawaited(_discardUnlockedWorkspace());
      });
    }
  }

  Future<void> _discardUnlockedWorkspace() async {
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    _lockTimer?.cancel();
    _stopSyncScheduler();
    _reminderTimer?.cancel();
    _whatsAppSchedulerAuthorized = false;
    final isPortable = workspace?.salt != null;
    await _stopSyncServer();
    workspace = null;
    data = <String, dynamic>{};
    if (!mounted) return;
    setState(() {
      ready = false;
      currentUser = {};
      if (isPortable) {
        workspaceOpen = false;
        portableUnlock = true;
      }
    });
  }

  Future<void> _stopSyncServer() async {
    final server = _syncServer;
    _syncServer = null;
    if (server != null) await server.close();
    if (mounted) setState(() {});
  }

  Future<void> _startSyncServer() async {
    if (_syncServer != null) return;
    final configuredPort = int.tryParse('${data['syncServerPort'] ?? 0}') ?? 0;
    final configuredSecret = '${data['syncServerSecret'] ?? ''}';
    final server = await LocalSyncServer.start(
      port: configuredPort,
      secret: configuredSecret.isEmpty ? null : configuredSecret,
      read: () async => data,
      save: (incoming) async {
        if (!mounted || !ready || workspace == null) {
          throw StateError('Unlock the workspace to receive sync changes.');
        }
        final merged = mergeSyncSnapshotWithCurrent(
          current: data,
          snapshot: incoming,
        );
        _appendSyncAudit(merged, 'Changes received from a paired device.');
        await workspace!.save(merged);
        data = merged;
        if (mounted) setState(() {});
      },
    );
    try {
      if (configuredPort == 0 || configuredSecret.isEmpty) {
        final draft = _draft();
        draft['syncServerPort'] = server.port;
        draft['syncServerSecret'] = server.secret;
        await workspace!.save(draft);
        data = draft;
      }
      _syncServer = server;
      if (mounted) setState(() {});
    } catch (_) {
      await server.close();
      rethrow;
    }
  }

  void _startSyncScheduler() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(const Duration(minutes: 2), (_) {
      unawaited(_syncSavedDevices());
    });
    unawaited(_syncSavedDevices());
  }

  void _stopSyncScheduler() {
    _syncTimer?.cancel();
    _syncTimer = null;
  }

  Future<void> _syncSavedDevices() async {
    if (!ready ||
        !mounted ||
        workspace == null ||
        _syncBusy ||
        !_can('settings')) {
      return;
    }
    final peers = (data['syncPeers'] as List? ?? const [])
        .whereType<Map>()
        .map((peer) => Map<String, dynamic>.from(peer))
        .where((peer) => peer['autoSync'] == true)
        .toList();
    if (peers.isEmpty) return;
    _syncBusy = true;
    try {
      await _ensureSyncMetadata();
      for (final peer in peers) {
        if (!ready || !mounted || workspace == null) break;
        final deviceId = '${peer['deviceId'] ?? ''}';
        try {
          final pairing = SyncPairing.fromCode('${peer['pairingCode'] ?? ''}');
          final result = await synchronizeWithPair(
            pairing: pairing,
            localData: data,
            save: (snapshot) async {
              if (workspace == null || !ready) {
                throw StateError('Workspace is locked.');
              }
              final merged = mergeSyncSnapshotWithCurrent(
                current: data,
                snapshot: snapshot,
              );
              await workspace!.save(merged);
              data = merged;
            },
          );
          final latest = mergeSyncSnapshotWithCurrent(
            current: data,
            snapshot: result.data,
          );
          final savedPeers = (latest['syncPeers'] as List? ?? const [])
              .whereType<Map>()
              .map((value) => Map<String, dynamic>.from(value))
              .toList();
          final index = savedPeers.indexWhere(
            (value) => '${value['deviceId']}' == deviceId,
          );
          if (index >= 0) {
            savedPeers[index]['lastSyncAt'] = DateTime.now().toIso8601String();
            savedPeers[index]['lastError'] = '';
            savedPeers[index]['lastSent'] = result.sent;
            savedPeers[index]['lastReceived'] = result.received;
          }
          latest['syncPeers'] = savedPeers;
          if (result.sent > 0 || result.received > 0 || result.conflicts > 0) {
            _appendSyncAudit(
              latest,
              'Automatic sync with ${peer['name'] ?? deviceId}: sent ${result.sent}, received ${result.received}, ${result.conflicts} conflicts.',
            );
          }
          await workspace!.save(latest);
          data = latest;
          if (mounted) setState(() {});
        } catch (error) {
          final latest = _draft();
          final savedPeers = (latest['syncPeers'] as List? ?? const [])
              .whereType<Map>()
              .map((value) => Map<String, dynamic>.from(value))
              .toList();
          final index = savedPeers.indexWhere(
            (value) => '${value['deviceId']}' == deviceId,
          );
          if (index >= 0) {
            savedPeers[index]['lastAttemptAt'] = DateTime.now()
                .toIso8601String();
            savedPeers[index]['lastError'] = '$error';
          }
          latest['syncPeers'] = savedPeers;
          if (workspace != null && ready) {
            await workspace!.save(latest);
            data = latest;
            if (mounted) setState(() {});
          }
        }
      }
    } finally {
      _syncBusy = false;
    }
  }

  Future<void> _createFirstUser(String username, String password) async {
    final salt = randomBytes(16);
    final user = {
      'id': _id(),
      'username': username.trim(),
      'usernameKey': usernameKey(username),
      'role': 'Owner',
      'salt': base64Encode(salt),
      'passwordHash': hashUserPassword(password, salt),
      'passwordIterations': passwordIterations,
      'createdAt': DateTime.now().toIso8601String(),
    };
    final draft = Map<String, dynamic>.from(data);
    draft['users'] = [...(data['users'] as List), user];
    final changes = summarizeAuditChanges(data, draft);
    (draft['audit'] as List).insert(0, {
      'action': 'Owner account created',
      'detail': username,
      'changes': changes,
      'at': DateTime.now().toIso8601String(),
      'user': username,
    });
    await workspace!.save(draft);
    data = draft;
    needsFirstUser = false;
    await _unlockWithUser(user);
  }

  Future<void> _login(String username, String password) async {
    final wait = _loginAttempts.remaining(DateTime.now());
    if (wait > Duration.zero) {
      throw FormatException(_loginWaitMessage(wait));
    }
    if (workspace == null) {
      final setup = await secureStorage.read(key: 'aangan.setup');
      final secret = await secureStorage.read(key: 'aangan.key');
      if (setup == null || secret == null) {
        throw const FormatException(
          'The installed workspace key is unavailable.',
        );
      }
      final config = jsonDecode(setup) as Map<String, dynamic>;
      if (config['mode'] == 'Portable') {
        throw const FormatException('Unlock the portable workspace first.');
      }
      final directory = await getApplicationSupportDirectory();
      final candidate = EncryptedWorkspaceRepository(
        BusinessStore(Directory(directory.path), enc.Key.fromBase64(secret)),
      );
      final loaded = _normalize(await candidate.load());
      final removedCloudAi = _removeLegacyCloudAiSettings(loaded);
      if (removedCloudAi) await candidate.save(loaded);
      data = loaded;
      workspace = candidate;
    }
    final users = data['users'] as List;
    if (users.isEmpty) {
      if (mounted) setState(() => needsFirstUser = true);
      return;
    }
    final normalized = usernameKey(username);
    final user = users
        .cast<Map>()
        .where(
          (u) =>
              (u['usernameKey'] ?? usernameKey('${u['username']}')) ==
              normalized,
        )
        .firstOrNull;
    if (user == null ||
        !verifyUserPassword(
          password,
          '${user['salt']}',
          '${user['passwordHash']}',
          iterations: userPasswordIterations(user['passwordIterations']),
        )) {
      await _discardUnlockedWorkspace();
      final wait = _loginAttempts.recordFailure(DateTime.now());
      await _persistInstalledLoginAttempts(clear: false);
      if (wait > Duration.zero) {
        throw FormatException(_loginWaitMessage(wait));
      }
      throw const FormatException('Username or password is incorrect.');
    }
    final authenticated = await _upgradeUserPasswordHash(
      Map<String, dynamic>.from(user),
      password,
    );
    _loginAttempts.reset();
    await _persistInstalledLoginAttempts(clear: true);
    await _unlockWithUser(authenticated);
  }

  Future<Map<String, dynamic>> _upgradeUserPasswordHash(
    Map<String, dynamic> user,
    String password,
  ) async {
    if (userPasswordIterations(user['passwordIterations']) ==
        passwordIterations) {
      return user;
    }
    final updated = upgradeUserPasswordHash(user, password);

    final draft = _draft();
    final users = List<dynamic>.from(draft['users'] as List);
    final index = users.indexWhere((entry) => entry['id'] == updated['id']);
    if (index < 0) return user;
    users[index] = updated;
    draft['users'] = users;
    (draft['audit'] as List).insert(0, {
      'action': 'Password hash strengthened',
      'detail': updated['username'],
      'changes': summarizeAuditChanges(data, draft),
      'at': DateTime.now().toIso8601String(),
      'user': updated['username'],
    });
    await workspace!.save(draft);
    data = draft;
    return updated;
  }

  Future<void> _manageUsers() async {
    if (!_can('users')) {
      _notice('Only the owner can manage users.');
      return;
    }
    final username = TextEditingController();
    final password = TextEditingController();
    String role = 'Cashier';
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('Add team member'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: username,
                  decoration: const InputDecoration(labelText: 'Login name'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: role,
                  decoration: const InputDecoration(labelText: 'Role'),
                  items: const ['Manager', 'Cashier', 'Inventory staff']
                      .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                      .toList(),
                  onChanged: (v) => refresh(() => role = v!),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: password,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Password (8+ characters)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, {
                'username': username.text.trim(),
                'password': password.text,
                'role': role,
              }),
              child: const Text('Add user'),
            ),
          ],
        ),
      ),
    );
    if (values == null) return;
    final name = values['username']!.trim();
    final secret = values['password']!;
    if (name.isEmpty || secret.length < 8) {
      _notice('Enter a login name and a password with 8 or more characters.');
      return;
    }
    if ((data['users'] as List).any(
      (u) => usernameKey(u['username']) == usernameKey(name),
    )) {
      _notice('That login name already exists.');
      return;
    }
    final salt = randomBytes(16);
    final draft = _draft();
    (draft['users'] as List).add({
      'id': _id(),
      'username': name,
      'usernameKey': usernameKey(name),
      'role': values['role'],
      'salt': base64Encode(salt),
      'passwordHash': hashUserPassword(secret, salt),
      'passwordIterations': passwordIterations,
      'createdAt': DateTime.now().toIso8601String(),
    });
    await _commit(
      draft,
      action: 'User added',
      detail: '$name · ${values['role']}',
    );
  }

  Future<void> _manageRolePermissions() async {
    if (!_can('users')) {
      _notice('Only the owner can change team access.');
      return;
    }
    const roles = ['Manager', 'Cashier', 'Inventory staff'];
    var role = roles.first;
    final settings = data['settings'] as Map? ?? const {};
    final saved = settings['rolePermissionOverrides'] as Map? ?? const {};
    final selected = <String, Set<String>>{
      for (final item in roles)
        item: permissionsForRole(
          item,
          overrides: saved.cast<String, dynamic>(),
        ),
    };
    final changed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('Team access'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: role,
                  decoration: const InputDecoration(labelText: 'Role'),
                  items: roles
                      .map(
                        (item) =>
                            DropdownMenuItem(value: item, child: Text(item)),
                      )
                      .toList(),
                  onChanged: (value) => refresh(() => role = value ?? role),
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      children: configurablePermissions.entries.map((entry) {
                        return CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(entry.value),
                          value: selected[role]!.contains(entry.key),
                          onChanged: (enabled) => refresh(() {
                            if (enabled == true) {
                              selected[role]!.add(entry.key);
                            } else {
                              selected[role]!.remove(entry.key);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                  ),
                ),
                const Text(
                  'Only the Owner can manage users or change team access.',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save access'),
            ),
          ],
        ),
      ),
    );
    if (changed != true) return;
    final draft = _draft();
    final updatedSettings = Map<String, dynamic>.from(
      (draft['settings'] as Map? ?? const {}).cast<String, dynamic>(),
    );
    updatedSettings['rolePermissionOverrides'] = {
      for (final item in roles) item: selected[item]!.toList()..sort(),
    };
    draft['settings'] = updatedSettings;
    await _commit(
      draft,
      action: 'Role permissions updated',
      detail: 'Manager, Cashier, and Inventory staff',
    );
  }

  Future<void> _manageChartOfAccounts() async {
    if (!_can('settings')) {
      _notice('Your account cannot change the chart of accounts.');
      return;
    }
    final values = await _fieldsDialog(
      'Add chart account',
      [('name', 'Account name'), ('type', 'Account type')],
      initial: const {'type': 'Expense'},
      selectOptions: {'type': accountTypes},
    );
    if (values == null) return;
    final name = values['name']!.trim();
    final existing = chartOfAccounts(data).keys;
    if (name.isEmpty ||
        existing.any(
          (account) => account.toLowerCase() == name.toLowerCase(),
        )) {
      _notice('Enter a unique account name.');
      return;
    }
    final draft = _draft();
    (draft['chartOfAccounts'] as List).add({
      'name': name,
      'type': values['type'],
      'createdAt': DateTime.now().toIso8601String(),
    });
    await _commit(
      draft,
      action: 'Chart account added',
      detail: '$name · ${values['type']}',
    );
  }

  Future<void> _manageCostCentres() async {
    if (!_can('settings')) {
      _notice('Your account cannot manage cost centres.');
      return;
    }
    while (mounted) {
      if (!mounted) return;
      final categories = (data['costCategories'] as List? ?? const [])
          .whereType<Map>()
          .toList();
      final centres = (data['costCenters'] as List? ?? const [])
          .whereType<Map>()
          .toList();
      final categoryNames = {
        for (final category in categories)
          '${category['id']}': '${category['name']}',
      };
      final action = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Cost centres and categories'),
          content: SizedBox(
            width: 520,
            height: 480,
            child: ListView(
              children: [
                Text(
                  'Cost categories',
                  style: Theme.of(ctx).textTheme.titleSmall,
                ),
                for (final category in categories)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${category['name']}'),
                    subtitle: Text(
                      '${centres.where((centre) => centre['categoryId'] == category['id']).length} cost centres',
                    ),
                    trailing: IconButton(
                      tooltip: 'Edit category',
                      onPressed: () =>
                          Navigator.pop(ctx, 'category:${category['id']}'),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    onTap: () =>
                        Navigator.pop(ctx, 'category:${category['id']}'),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pop(ctx, 'addCategory'),
                    icon: const Icon(Icons.add),
                    label: const Text('Add category'),
                  ),
                ),
                const Divider(height: 24),
                Text('Cost centres', style: Theme.of(ctx).textTheme.titleSmall),
                if (centres.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      'Add a category, then create its cost centres.',
                    ),
                  ),
                for (final centre in centres)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${centre['name']}'),
                    subtitle: Text(
                      '${categoryNames['${centre['categoryId']}'] ?? 'Category missing'} · ${centre['active'] == false ? 'Inactive' : 'Active'}',
                    ),
                    leading: IconButton(
                      tooltip: centre['active'] == false
                          ? 'Activate centre'
                          : 'Deactivate centre',
                      onPressed: () =>
                          Navigator.pop(ctx, 'toggleCentre:${centre['id']}'),
                      icon: Icon(
                        centre['active'] == false
                            ? Icons.toggle_off_outlined
                            : Icons.toggle_on_outlined,
                      ),
                    ),
                    trailing: IconButton(
                      tooltip: 'Edit centre',
                      onPressed: () =>
                          Navigator.pop(ctx, 'centre:${centre['id']}'),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    onTap: () => Navigator.pop(ctx, 'centre:${centre['id']}'),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: categories.isEmpty
                        ? null
                        : () => Navigator.pop(ctx, 'addCentre'),
                    icon: const Icon(Icons.add),
                    label: const Text('Add cost centre'),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Inactive centres remain in past reports and cannot receive new allocations.',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'done'),
              child: const Text('Done'),
            ),
          ],
        ),
      );
      if (!mounted || action == null || action == 'done') return;
      if (action == 'addCategory') {
        await _editCostCategory();
      } else if (action.startsWith('category:')) {
        await _editCostCategory(action.substring('category:'.length));
      } else if (action == 'addCentre') {
        await _editCostCentre();
      } else if (action.startsWith('centre:')) {
        await _editCostCentre(action.substring('centre:'.length));
      } else if (action.startsWith('toggleCentre:')) {
        await _toggleCostCentre(action.substring('toggleCentre:'.length));
      }
    }
  }

  Future<void> _editCostCategory([String? id]) async {
    final existing = (data['costCategories'] as List? ?? const [])
        .whereType<Map>()
        .where((category) => '${category['id']}' == id)
        .firstOrNull;
    final values = await _fieldsDialog(
      existing == null ? 'Add cost category' : 'Edit cost category',
      [('name', 'Category name')],
      initial: existing,
    );
    if (values == null) return;
    final name = values['name']!.trim();
    final categories = (data['costCategories'] as List? ?? const [])
        .whereType<Map>();
    if (name.isEmpty ||
        categories.any(
          (category) =>
              '${category['id']}' != id &&
              '${category['name']}'.trim().toLowerCase() == name.toLowerCase(),
        )) {
      _notice('Enter a unique cost category name.');
      return;
    }
    final draft = _draft();
    final records = draft['costCategories'] as List;
    if (existing == null) {
      records.add({
        'id': _id(),
        'name': name,
        'createdAt': DateTime.now().toIso8601String(),
      });
    } else {
      final updated = records.firstWhere((row) => row['id'] == id);
      updated['name'] = name;
    }
    await _commit(
      draft,
      action: existing == null ? 'Cost category added' : 'Cost category edited',
      detail: name,
    );
  }

  Future<void> _editCostCentre([String? id]) async {
    final categories = (data['costCategories'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    if (categories.isEmpty) {
      _notice('Add a cost category first.');
      return;
    }
    final existing = (data['costCenters'] as List? ?? const [])
        .whereType<Map>()
        .where((centre) => '${centre['id']}' == id)
        .firstOrNull;
    final name = TextEditingController(text: '${existing?['name'] ?? ''}');
    var categoryId =
        categories.any(
          (category) => '${category['id']}' == '${existing?['categoryId']}',
        )
        ? '${existing?['categoryId']}'
        : '${categories.first['id']}';
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text(
            existing == null ? 'Add cost centre' : 'Edit cost centre',
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Centre name'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: categoryId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: categories
                      .map(
                        (category) => DropdownMenuItem(
                          value: '${category['id']}',
                          child: Text('${category['name']}'),
                        ),
                      )
                      .toList(),
                  onChanged: (value) =>
                      refresh(() => categoryId = value ?? categoryId),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, {
                'name': name.text.trim(),
                'categoryId': categoryId,
              }),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    if (values == null) return;
    final cleanName = values['name'] ?? '';
    final centreRecords = (data['costCenters'] as List? ?? const [])
        .whereType<Map>();
    if (cleanName.isEmpty ||
        centreRecords.any(
          (centre) =>
              '${centre['id']}' != id &&
              '${centre['categoryId']}' == values['categoryId'] &&
              '${centre['name']}'.trim().toLowerCase() ==
                  cleanName.toLowerCase(),
        )) {
      _notice('Enter a unique cost centre name within this category.');
      return;
    }
    final draft = _draft();
    final records = draft['costCenters'] as List;
    if (existing == null) {
      records.add({
        'id': _id(),
        'name': cleanName,
        'categoryId': values['categoryId'],
        'active': true,
        'createdAt': DateTime.now().toIso8601String(),
      });
    } else {
      final updated = records.firstWhere((row) => row['id'] == id);
      updated['name'] = cleanName;
      updated['categoryId'] = values['categoryId'];
    }
    await _commit(
      draft,
      action: existing == null ? 'Cost centre added' : 'Cost centre edited',
      detail:
          '$cleanName · ${categories.firstWhere((category) => '${category['id']}' == values['categoryId'])['name']}',
    );
  }

  Future<void> _toggleCostCentre(String id) async {
    final draft = _draft();
    final centre = (draft['costCenters'] as List).firstWhere(
      (row) => row['id'] == id,
    );
    final active = centre['active'] == false;
    centre['active'] = active;
    await _commit(
      draft,
      action: active ? 'Cost centre activated' : 'Cost centre deactivated',
      detail: '${centre['name']}',
    );
  }

  Future<List<Map<String, dynamic>>?> _chooseCostAllocations({
    required double total,
    required String title,
  }) async {
    if (!total.isFinite || total <= 0) return <Map<String, dynamic>>[];
    final categories = (data['costCategories'] as List? ?? const [])
        .whereType<Map>()
        .where((category) => category['active'] != false)
        .toList();
    final categoryNames = {
      for (final category in categories)
        '${category['id']}': '${category['name']}',
    };
    final centres = (data['costCenters'] as List? ?? const [])
        .whereType<Map>()
        .where(
          (centre) =>
              centre['active'] != false &&
              categoryNames.containsKey('${centre['categoryId']}'),
        )
        .toList();
    if (centres.isEmpty) return <Map<String, dynamic>>[];
    final allocations = <Map<String, dynamic>>[
      {'centerId': '${centres.first['id']}', 'amount': TextEditingController()},
    ];
    double allocatedAmount() => allocations.fold<double>(
      0,
      (sum, row) =>
          sum +
          (double.tryParse((row['amount'] as TextEditingController).text) ?? 0),
    );
    String error = '';
    final result = await showDialog<List<Map<String, dynamic>>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 560,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Allocate ${_money(total)} across cost centres. You can split the amount or skip allocation.',
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        for (var index = 0; index < allocations.length; index++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: DropdownButtonFormField<String>(
                                    initialValue:
                                        '${allocations[index]['centerId']}',
                                    isExpanded: true,
                                    decoration: const InputDecoration(
                                      labelText: 'Cost centre',
                                    ),
                                    items: centres.map((centre) {
                                      final category =
                                          categoryNames['${centre['categoryId']}'] ??
                                          '';
                                      return DropdownMenuItem(
                                        value: '${centre['id']}',
                                        child: Text(
                                          '${centre['name']} · $category',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      );
                                    }).toList(),
                                    onChanged: (value) => refresh(() {
                                      if (value != null) {
                                        allocations[index]['centerId'] = value;
                                      }
                                    }),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller:
                                        allocations[index]['amount']
                                            as TextEditingController,
                                    onChanged: (_) => refresh(() {}),
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: const InputDecoration(
                                      labelText: 'Amount',
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Remove allocation',
                                  onPressed: allocations.length == 1
                                      ? null
                                      : () => refresh(() {
                                          final removed = allocations.removeAt(
                                            index,
                                          );
                                          (removed['amount']
                                                  as TextEditingController)
                                              .dispose();
                                        }),
                                  icon: const Icon(Icons.remove_circle_outline),
                                ),
                              ],
                            ),
                          ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => refresh(
                              () => allocations.add({
                                'centerId': '${centres.first['id']}',
                                'amount': TextEditingController(),
                              }),
                            ),
                            icon: const Icon(Icons.add),
                            label: const Text('Add split'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text('Remaining ${_money(total - allocatedAmount())}'),
                ),
                if (error.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      error,
                      style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, <Map<String, dynamic>>[]),
              child: const Text('Skip allocation'),
            ),
            FilledButton(
              onPressed: () {
                final seen = <String>{};
                final values = <Map<String, dynamic>>[];
                for (final row in allocations) {
                  final centerId = '${row['centerId']}';
                  final amount = double.tryParse(
                    (row['amount'] as TextEditingController).text.trim(),
                  );
                  if (!seen.add(centerId) ||
                      amount == null ||
                      !amount.isFinite ||
                      amount <= 0) {
                    refresh(
                      () => error = 'Use unique centres and positive amounts for every split.',
                    );
                    return;
                  }
                  values.add({'centerId': centerId, 'amount': amount});
                }
                final sum = values.fold<double>(
                  0,
                  (current, row) => current + (row['amount'] as double),
                );
                if ((sum - total).abs() > 0.009) {
                  refresh(
                    () => error = 'Allocations must total ${_money(total)}.',
                  );
                  return;
                }
                Navigator.pop(ctx, values);
              },
              child: const Text('Save allocation'),
            ),
          ],
        ),
      ),
    );
    for (final row in allocations) {
      (row['amount'] as TextEditingController).dispose();
    }
    return result;
  }

  Future<void> _manageBudgets() async {
    if (!_can('settings')) {
      _notice('Your account cannot manage budgets.');
      return;
    }
    while (mounted) {
      if (!mounted) return;
      final budgets = (data['budgets'] as List? ?? const [])
          .whereType<Map>()
          .toList();
      final centres = (data['costCenters'] as List? ?? const [])
          .whereType<Map>()
          .toList();
      final action = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Budgets'),
          content: SizedBox(
            width: 560,
            height: 460,
            child: ListView(
              children: [
                if (budgets.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('No budgets have been saved yet.'),
                  ),
                for (final budget in budgets)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${budget['name']}'),
                    subtitle: Text(
                      '${budget['account']} · ${_money(_number(budget['amount']))} · ${_date('${budget['periodStart']}')} to ${_date('${budget['periodEnd']}')} · ${centres.where((centre) => centre['id'] == budget['costCenterId']).firstOrNull?['name'] ?? 'All centres'} · ${budget['active'] == false ? 'Inactive' : 'Active'}',
                    ),
                    leading: IconButton(
                      tooltip: budget['active'] == false
                          ? 'Activate budget'
                          : 'Deactivate budget',
                      onPressed: () =>
                          Navigator.pop(ctx, 'toggle:${budget['id']}'),
                      icon: Icon(
                        budget['active'] == false
                            ? Icons.toggle_off_outlined
                            : Icons.toggle_on_outlined,
                      ),
                    ),
                    trailing: IconButton(
                      tooltip: 'Edit budget',
                      onPressed: () =>
                          Navigator.pop(ctx, 'edit:${budget['id']}'),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    onTap: () => Navigator.pop(ctx, 'edit:${budget['id']}'),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pop(ctx, 'add'),
                    icon: const Icon(Icons.add),
                    label: const Text('Add budget'),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Variance compares posted actuals with an even day-by-day plan for the budget period.',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'done'),
              child: const Text('Done'),
            ),
          ],
        ),
      );
      if (!mounted || action == null || action == 'done') return;
      if (action == 'add') {
        await _editBudget();
      } else if (action.startsWith('edit:')) {
        await _editBudget(action.substring('edit:'.length));
      } else if (action.startsWith('toggle:')) {
        await _toggleBudget(action.substring('toggle:'.length));
      }
    }
  }

  Future<void> _editBudget([String? id]) async {
    final accounts =
        chartOfAccounts(data).entries
            .where((entry) => {'Income', 'Expense'}.contains(entry.value))
            .toList()
          ..sort((a, b) => a.key.compareTo(b.key));
    if (accounts.isEmpty) {
      _notice('Add an income or expense account before creating a budget.');
      return;
    }
    final existing = (data['budgets'] as List? ?? const [])
        .whereType<Map>()
        .where((budget) => '${budget['id']}' == id)
        .firstOrNull;
    final centers = (data['costCenters'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final categories = (data['costCategories'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final categoryNames = {
      for (final category in categories)
        '${category['id']}': '${category['name']}',
    };
    final name = TextEditingController(text: '${existing?['name'] ?? ''}');
    final amount = TextEditingController(
      text: existing == null ? '' : '${existing['amount']}',
    );
    var selectedAccount =
        accounts.any((account) => account.key == existing?['account'])
        ? '${existing?['account']}'
        : accounts.first.key;
    var selectedCenterId =
        centers.any(
          (centre) => '${centre['id']}' == '${existing?['costCenterId'] ?? ''}',
        )
        ? '${existing?['costCenterId'] ?? ''}'
        : '';
    var periodStart =
        DateTime.tryParse('${existing?['periodStart'] ?? ''}') ??
        DateTime(DateTime.now().year, DateTime.now().month, 1);
    var periodEnd =
        DateTime.tryParse('${existing?['periodEnd'] ?? ''}') ??
        DateTime(DateTime.now().year, DateTime.now().month + 1, 0);
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text(existing == null ? 'Add budget' : 'Edit budget'),
          content: SizedBox(
            width: 470,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'Budget name'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: selectedAccount,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Income or expense account',
                    ),
                    items: accounts
                        .map(
                          (entry) => DropdownMenuItem(
                            value: entry.key,
                            child: Text('${entry.key} · ${entry.value}'),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => refresh(
                      () => selectedAccount = value ?? selectedAccount,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: selectedCenterId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Cost centre'),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('All centres'),
                      ),
                      ...centers.map((centre) {
                        final category =
                            categoryNames['${centre['categoryId']}'] ??
                            'Category missing';
                        final inactive =
                            centre['active'] == false ||
                            !categoryNames.containsKey(
                              '${centre['categoryId']}',
                            );
                        return DropdownMenuItem(
                          value: '${centre['id']}',
                          child: Text(
                            '${centre['name']} · $category${inactive ? ' · inactive' : ''}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }),
                    ],
                    onChanged: (value) =>
                        refresh(() => selectedCenterId = value ?? ''),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Budget amount (₹)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final selected = await showDatePicker(
                              context: ctx,
                              initialDate: periodStart,
                              firstDate: DateTime(1900),
                              lastDate: DateTime(2100),
                            );
                            if (selected != null) {
                              refresh(() => periodStart = selected);
                            }
                          },
                          child: Text(
                            'From ${_date(periodStart.toIso8601String())}',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final selected = await showDatePicker(
                              context: ctx,
                              initialDate: periodEnd.isBefore(periodStart)
                                  ? periodStart
                                  : periodEnd,
                              firstDate: DateTime(1900),
                              lastDate: DateTime(2100),
                            );
                            if (selected != null) {
                              refresh(() => periodEnd = selected);
                            }
                          },
                          child: Text(
                            'Through ${_date(periodEnd.toIso8601String())}',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Budgets can cover any date period. Cost-centre budgets include only entries allocated to that centre.',
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, {
                'name': name.text.trim(),
                'account': selectedAccount,
                'costCenterId': selectedCenterId,
                'amount': double.tryParse(amount.text.trim()) ?? double.nan,
                'periodStart': periodStart,
                'periodEnd': periodEnd,
              }),
              child: const Text('Save budget'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    amount.dispose();
    if (result == null || !mounted) return;
    try {
      final updated = buildBudget(
        data: data,
        name: '${result['name']}',
        account: '${result['account']}',
        periodStart: result['periodStart'] as DateTime,
        periodEnd: result['periodEnd'] as DateTime,
        amount: result['amount'] as double,
        costCenterId: '${result['costCenterId']}',
        id: id ?? _id(),
        excludeId: id,
      );
      updated['active'] = existing?['active'] != false;
      final draft = _draft();
      final records = draft['budgets'] as List;
      final index = records.indexWhere((budget) => budget['id'] == id);
      updated['createdAt'] =
          existing?['createdAt'] ?? DateTime.now().toIso8601String();
      updated['updatedAt'] = DateTime.now().toIso8601String();
      if (index < 0) {
        records.insert(0, updated);
      } else {
        records[index] = updated;
      }
      await _commit(
        draft,
        action: existing == null ? 'Budget added' : 'Budget edited',
        detail:
            '${updated['name']} · ${updated['account']} · ${_money(_number(updated['amount']))}',
      );
    } on FormatException catch (error) {
      _notice(error.message);
    }
  }

  Future<void> _toggleBudget(String id) async {
    final draft = _draft();
    final budget = (draft['budgets'] as List).firstWhere(
      (record) => record['id'] == id,
    );
    final active = budget['active'] == false;
    budget['active'] = active;
    budget['updatedAt'] = DateTime.now().toIso8601String();
    await _commit(
      draft,
      action: active ? 'Budget activated' : 'Budget deactivated',
      detail: '${budget['name']}',
    );
  }

  Future<void> _manageScenarios() async {
    if (!_can('settings')) {
      _notice('Your account cannot manage scenarios.');
      return;
    }
    while (mounted) {
      if (!mounted) return;
      final scenarios = (data['scenarios'] as List? ?? const [])
          .whereType<Map>()
          .toList();
      final action = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Scenario planning'),
          content: SizedBox(
            width: 650,
            height: 460,
            child: ListView(
              children: [
                if (scenarios.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('No scenarios have been saved yet.'),
                  ),
                for (final scenario in scenarios)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: IconButton(
                      tooltip: scenario['active'] == false
                          ? 'Activate scenario'
                          : 'Deactivate scenario',
                      onPressed: () =>
                          Navigator.pop(ctx, 'toggle:${scenario['id']}'),
                      icon: Icon(
                        scenario['active'] == false
                            ? Icons.toggle_off_outlined
                            : Icons.toggle_on_outlined,
                      ),
                    ),
                    title: Text('${scenario['name']}'),
                    subtitle: Text(
                      '${scenario['includeActuals'] == false ? 'Projection only' : 'Include actuals'} · ${(scenario['includedVoucherTypes'] as List? ?? const []).join(', ')} · ${(data['scenarioVouchers'] as List? ?? const []).where((voucher) => voucher is Map && voucher['scenarioId'] == scenario['id'] && voucher['active'] != false).length} active entries',
                    ),
                    trailing: Wrap(
                      spacing: 4,
                      children: [
                        IconButton(
                          tooltip: 'Scenario entries',
                          onPressed: () =>
                              Navigator.pop(ctx, 'vouchers:${scenario['id']}'),
                          icon: const Icon(Icons.receipt_long_outlined),
                        ),
                        IconButton(
                          tooltip: 'Edit scenario',
                          onPressed: () =>
                              Navigator.pop(ctx, 'edit:${scenario['id']}'),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                      ],
                    ),
                    onTap: () =>
                        Navigator.pop(ctx, 'vouchers:${scenario['id']}'),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pop(ctx, 'add'),
                    icon: const Icon(Icons.add),
                    label: const Text('Create scenario'),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Optional, memorandum, and reversing vouchers are stored separately and do not change actual books.',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'done'),
              child: const Text('Done'),
            ),
          ],
        ),
      );
      if (!mounted || action == null || action == 'done') return;
      if (action == 'add') {
        await _editScenario();
      } else if (action.startsWith('edit:')) {
        await _editScenario(action.substring('edit:'.length));
      } else if (action.startsWith('toggle:')) {
        await _toggleScenario(action.substring('toggle:'.length));
      } else if (action.startsWith('vouchers:')) {
        await _manageScenarioVouchers(action.substring('vouchers:'.length));
      }
    }
  }

  Future<void> _editScenario([String? id]) async {
    final existing = (data['scenarios'] as List? ?? const [])
        .whereType<Map>()
        .where((scenario) => '${scenario['id'] ?? ''}' == (id ?? ''))
        .firstOrNull;
    final name = TextEditingController(text: '${existing?['name'] ?? ''}');
    var includeActuals = existing?['includeActuals'] != false;
    final includedTypes =
        (existing?['includedVoucherTypes'] as List? ?? scenarioVoucherTypes)
            .map((type) => '$type')
            .toSet();
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text(existing == null ? 'Create scenario' : 'Edit scenario'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(
                      labelText: 'Scenario name',
                    ),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: includeActuals,
                    title: const Text('Include actual books'),
                    subtitle: const Text(
                      'Show saved accounting entries together with scenario entries.',
                    ),
                    onChanged: (value) =>
                        refresh(() => includeActuals = value ?? true),
                  ),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.only(top: 8, bottom: 4),
                      child: Text('Include these voucher types'),
                    ),
                  ),
                  for (final type in scenarioVoucherTypes)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: includedTypes.contains(type),
                      title: Text(type),
                      onChanged: (value) => refresh(() {
                        if (value == true) {
                          includedTypes.add(type);
                        } else {
                          includedTypes.remove(type);
                        }
                      }),
                    ),
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Only selected types appear in projected reports. Reversing journals cancel on the day after their applicable-through date.',
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, {
                'name': name.text,
                'includeActuals': includeActuals,
                'includedVoucherTypes': includedTypes.toList(),
              }),
              child: const Text('Save scenario'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    if (result == null || !mounted) return;
    try {
      final updated = buildScenario(
        data: data,
        name: '${result['name']}',
        includeActuals: result['includeActuals'] as bool,
        includedVoucherTypes: (result['includedVoucherTypes'] as List)
            .map((type) => '$type')
            .toList(),
        id: id ?? _id(),
        excludeId: id,
      );
      updated['active'] = existing?['active'] != false;
      updated['createdAt'] =
          existing?['createdAt'] ?? DateTime.now().toIso8601String();
      updated['updatedAt'] = DateTime.now().toIso8601String();
      final draft = _draft();
      final records = draft['scenarios'] as List;
      final index = records.indexWhere((scenario) => scenario['id'] == id);
      if (index < 0) {
        records.insert(0, updated);
      } else {
        records[index] = updated;
      }
      await _commit(
        draft,
        action: existing == null ? 'Scenario created' : 'Scenario edited',
        detail:
            '${updated['name']} · ${(updated['includedVoucherTypes'] as List).join(', ')}',
      );
    } on FormatException catch (error) {
      _notice(error.message);
    }
  }

  Future<void> _toggleScenario(String id) async {
    final draft = _draft();
    final scenario = (draft['scenarios'] as List).firstWhere(
      (record) => record['id'] == id,
    );
    final active = scenario['active'] == false;
    scenario['active'] = active;
    scenario['updatedAt'] = DateTime.now().toIso8601String();
    await _commit(
      draft,
      action: active ? 'Scenario activated' : 'Scenario deactivated',
      detail: '${scenario['name']}',
    );
  }

  Future<void> _manageScenarioVouchers(String scenarioId) async {
    if (!_can('settings')) {
      _notice('Your account cannot manage scenario entries.');
      return;
    }
    while (mounted) {
      if (!mounted) return;
      final scenario = (data['scenarios'] as List? ?? const [])
          .whereType<Map>()
          .where((record) => '${record['id']}' == scenarioId)
          .firstOrNull;
      if (scenario == null) return;
      final vouchers = (data['scenarioVouchers'] as List? ?? const [])
          .whereType<Map>()
          .where((voucher) => '${voucher['scenarioId']}' == scenarioId)
          .toList();
      final action = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('${scenario['name']} · entries'),
          content: SizedBox(
            width: 620,
            height: 430,
            child: ListView(
              children: [
                if (scenario['active'] == false)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Activate this scenario before adding entries.',
                    ),
                  ),
                if (vouchers.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('No scenario entries have been saved.'),
                  ),
                for (final voucher in vouchers)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: IconButton(
                      tooltip: voucher['active'] == false
                          ? 'Activate entry'
                          : 'Deactivate entry',
                      onPressed: () =>
                          Navigator.pop(ctx, 'toggle:${voucher['id']}'),
                      icon: Icon(
                        voucher['active'] == false
                            ? Icons.toggle_off_outlined
                            : Icons.toggle_on_outlined,
                      ),
                    ),
                    title: Text('${voucher['reference']}'),
                    subtitle: Text(
                      '${voucher['voucherType']}${voucher['documentType'] == null ? '' : ' · ${voucher['documentType']}'} · ${_date('${voucher['date']}')}${voucher['applicableUntil'] == null ? '' : ' · through ${_date('${voucher['applicableUntil']}')}'} · ${voucher['active'] == false ? 'Inactive' : 'Active'}',
                    ),
                    trailing: IconButton(
                      tooltip: 'Edit scenario entry',
                      onPressed: () =>
                          Navigator.pop(ctx, 'edit:${voucher['id']}'),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: scenario['active'] == false
                            ? null
                            : () => Navigator.pop(ctx, 'add'),
                        icon: const Icon(Icons.add),
                        label: const Text('Add journal entry'),
                      ),
                      OutlinedButton.icon(
                        onPressed: scenario['active'] == false
                            ? null
                            : () => Navigator.pop(ctx, 'add-transaction'),
                        icon: const Icon(Icons.point_of_sale_outlined),
                        label: const Text('Add sale / purchase projection'),
                      ),
                      OutlinedButton.icon(
                        onPressed: scenario['active'] == false
                            ? null
                            : () => Navigator.pop(ctx, 'add-settlement'),
                        icon: const Icon(Icons.payments_outlined),
                        label: const Text('Add receipt / payment projection'),
                      ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Scenario records are stored separately. Projected sales and purchases affect only the scenario report view, never posted books.',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'done'),
              child: const Text('Done'),
            ),
          ],
        ),
      );
      if (!mounted || action == null || action == 'done') return;
      if (action == 'add') {
        await _editScenarioVoucher(scenarioId);
      } else if (action == 'add-transaction') {
        await _editScenarioTransaction(scenarioId);
      } else if (action == 'add-settlement') {
        await _editScenarioSettlement(scenarioId);
      } else if (action.startsWith('edit:')) {
        final id = action.substring('edit:'.length);
        final voucher = (data['scenarioVouchers'] as List? ?? const [])
            .whereType<Map>()
            .where((record) => '${record['id'] ?? ''}' == id)
            .firstOrNull;
        if (voucher?['document'] is Map) {
          await _editScenarioTransaction(scenarioId, id);
        } else if (voucher?['documentType'] == 'Receipt' ||
            voucher?['documentType'] == 'Payment') {
          await _editScenarioSettlement(scenarioId, id);
        } else {
          await _editScenarioVoucher(scenarioId, id);
        }
      } else if (action.startsWith('toggle:')) {
        final id = action.substring('toggle:'.length);
        final draft = _draft();
        final voucher = (draft['scenarioVouchers'] as List).firstWhere(
          (record) => record['id'] == id,
        );
        final active = voucher['active'] == false;
        voucher['active'] = active;
        voucher['updatedAt'] = DateTime.now().toIso8601String();
        await _commit(
          draft,
          action: active
              ? 'Scenario entry activated'
              : 'Scenario entry deactivated',
          detail: '${voucher['reference']}',
        );
      }
    }
  }

  Future<void> _editScenarioTransaction(String scenarioId, [String? id]) async {
    if (!_can('settings')) {
      _notice('Your account cannot manage scenario entries.');
      return;
    }
    final scenario = (data['scenarios'] as List? ?? const [])
        .whereType<Map>()
        .where((record) => '${record['id'] ?? ''}' == scenarioId)
        .firstOrNull;
    if (scenario == null || scenario['active'] == false) {
      _notice('Activate the scenario before editing its entries.');
      return;
    }
    final existing = (data['scenarioVouchers'] as List? ?? const [])
        .whereType<Map>()
        .where((record) => '${record['id'] ?? ''}' == (id ?? ''))
        .firstOrNull;
    final existingDocument = existing?['document'] as Map?;
    final scenarioDocumentTypes =
        (scenario['includedVoucherTypes'] as List? ?? const [])
            .map((type) => '$type')
            .where((type) => const ['Optional', 'Memorandum'].contains(type))
            .toList();
    if (scenarioDocumentTypes.isEmpty) {
      _notice(
        'Enable Optional or Memorandum in this scenario before adding projected sales or purchases.',
      );
      return;
    }
    var scenarioVoucherType =
        scenarioDocumentTypes.contains(existing?['voucherType'])
        ? '${existing?['voucherType']}'
        : scenarioDocumentTypes.first;
    final availableKinds = <String>[
      if ((data['contacts'] as List? ?? const []).whereType<Map>().any(
        (contact) => contact['type'] == 'Customer',
      ))
        'sale',
      if ((data['contacts'] as List? ?? const []).whereType<Map>().any(
        (contact) => contact['type'] == 'Supplier',
      ))
        'purchase',
    ];
    if (availableKinds.isEmpty) {
      _notice('Add a customer or supplier before creating a projection.');
      return;
    }
    var kind =
        availableKinds.contains(
          existing?['documentType'] == 'Purchase' ? 'purchase' : 'sale',
        )
        ? (existing?['documentType'] == 'Purchase' ? 'purchase' : 'sale')
        : availableKinds.first;
    var contacts = (data['contacts'] as List? ?? const [])
        .whereType<Map>()
        .where(
          (contact) =>
              contact['type'] == (kind == 'sale' ? 'Customer' : 'Supplier'),
        )
        .toList();
    final products = (data['products'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    if (products.isEmpty) {
      _notice('Add a product before creating a projection.');
      return;
    }
    var contactId = '${existingDocument?['contactId'] ?? contacts.first['id']}';
    var date =
        DateTime.tryParse('${existing?['date'] ?? ''}') ?? DateTime.now();
    final dueDate =
        DateTime.tryParse('${existingDocument?['dueDate'] ?? ''}') ??
        date.add(const Duration(days: 30));
    Map<String, dynamic> newScenarioLine({Map? item}) {
      var selectedProductId = '${item?['productId'] ?? products.first['id']}';
      if (!products.any((product) => '${product['id']}' == selectedProductId)) {
        selectedProductId = '${products.first['id']}';
      }
      final product = products.firstWhere(
        (record) => '${record['id']}' == selectedProductId,
      );
      return {
        'productId': selectedProductId,
        'quantity': TextEditingController(text: '${item?['quantity'] ?? 1}'),
        'unitPrice': TextEditingController(
          text:
              '${item?['unitPrice'] ?? (kind == 'sale' ? product['price'] : product['cost'])}',
        ),
        'discount': TextEditingController(text: '${item?['discount'] ?? 0}'),
      };
    }

    final transactionItems = <Map<String, dynamic>>[];
    final savedItems = (existingDocument?['items'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    if (savedItems.isEmpty) {
      transactionItems.add(newScenarioLine());
    } else {
      transactionItems.addAll(
        savedItems.map((item) => newScenarioLine(item: item)),
      );
    }
    final paid = TextEditingController(
      text: '${existingDocument?['paid'] ?? 0}',
    );
    final registrations = gstRegistrationsForBusiness(data['business'] as Map);
    var businessGstin =
        '${existingDocument?['businessGstin'] ?? (registrations.isEmpty ? '' : registrations.first['gstin'])}';
    var paymentMode = '${existingDocument?['paymentMode'] ?? 'Credit'}';
    String? error;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          contacts = (data['contacts'] as List? ?? const [])
              .whereType<Map>()
              .where(
                (contact) =>
                    contact['type'] ==
                    (kind == 'sale' ? 'Customer' : 'Supplier'),
              )
              .toList();
          final effectiveContactId = contacts.any((c) => c['id'] == contactId)
              ? contactId
              : '${contacts.first['id']}';
          if (effectiveContactId != contactId) contactId = effectiveContactId;
          final paidAmount = double.tryParse(paid.text.trim());
          final previewLines = <TransactionLineInput>[];
          var previewLinesValid = transactionItems.isNotEmpty;
          for (final line in transactionItems) {
            final qty = double.tryParse(
              (line['quantity'] as TextEditingController).text.trim(),
            );
            final price = double.tryParse(
              (line['unitPrice'] as TextEditingController).text.trim(),
            );
            final lineDiscount = double.tryParse(
              (line['discount'] as TextEditingController).text.trim(),
            );
            if (qty == null ||
                price == null ||
                lineDiscount == null ||
                !qty.isFinite ||
                !price.isFinite ||
                !lineDiscount.isFinite ||
                qty <= 0 ||
                price < 0 ||
                lineDiscount < 0) {
              previewLinesValid = false;
              break;
            }
            previewLines.add(
              TransactionLineInput(
                productId: '${line['productId']}',
                quantity: qty,
                unitPrice: price,
                discount: lineDiscount,
              ),
            );
          }
          TransactionPreview? preview;
          if (previewLinesValid) {
            try {
              preview = calculateTransactionPreview(
                data: data,
                kind: kind,
                contactId: contactId,
                businessGstin: businessGstin,
                lines: previewLines,
                enforceAvailableStock: false,
              );
            } on FormatException {
              preview = null;
            }
          }
          return AlertDialog(
            title: Text(
              existing == null
                  ? 'Add scenario sale / purchase'
                  : 'Edit scenario sale / purchase',
            ),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: kind,
                      decoration: const InputDecoration(
                        labelText: 'Document type',
                      ),
                      items: availableKinds
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(
                                value == 'sale' ? 'Sale' : 'Purchase',
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (value) => refresh(() {
                        if (value == null || !availableKinds.contains(value)) {
                          return;
                        }
                        kind = value;
                        contacts = (data['contacts'] as List? ?? const [])
                            .whereType<Map>()
                            .where(
                              (contact) =>
                                  contact['type'] ==
                                  (kind == 'sale' ? 'Customer' : 'Supplier'),
                            )
                            .toList();
                        if (contacts.isEmpty) return;
                        contactId = '${contacts.first['id']}';
                        for (final line in transactionItems) {
                          final product = products.firstWhere(
                            (p) => p['id'] == line['productId'],
                            orElse: () => products.first,
                          );
                          (line['unitPrice'] as TextEditingController).text =
                              '${kind == 'sale' ? product['price'] : product['cost']}';
                        }
                      }),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: scenarioVoucherType,
                      decoration: const InputDecoration(
                        labelText: 'Scenario voucher type',
                      ),
                      items: scenarioDocumentTypes
                          .map(
                            (type) => DropdownMenuItem(
                              value: type,
                              child: Text(type),
                            ),
                          )
                          .toList(),
                      onChanged: (value) => refresh(() {
                        if (value != null) scenarioVoucherType = value;
                      }),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: contactId,
                      decoration: InputDecoration(
                        labelText: kind == 'sale' ? 'Customer' : 'Supplier',
                      ),
                      items: contacts
                          .map(
                            (contact) => DropdownMenuItem(
                              value: '${contact['id']}',
                              child: Text('${contact['name']}'),
                            ),
                          )
                          .toList(),
                      onChanged: (value) => refresh(() {
                        if (value != null) contactId = value;
                      }),
                    ),
                    const SizedBox(height: 8),
                    if (registrations.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue:
                            registrations.any(
                              (r) => r['gstin'] == businessGstin,
                            )
                            ? businessGstin
                            : '${registrations.first['gstin']}',
                        decoration: const InputDecoration(
                          labelText: 'Business GSTIN',
                        ),
                        items: registrations
                            .map(
                              (registration) => DropdownMenuItem(
                                value: '${registration['gstin']}',
                                child: Text(
                                  '${registration['name']} · ${registration['gstin']}',
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (value) => refresh(() {
                          if (value != null) businessGstin = value;
                        }),
                      ),
                    ],
                    for (
                      var index = 0;
                      index < transactionItems.length;
                      index++
                    ) ...[
                      const SizedBox(height: 8),
                      Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: DropdownButtonFormField<String>(
                                      initialValue:
                                          products.any(
                                            (product) =>
                                                product['id'] ==
                                                transactionItems[index]['productId'],
                                          )
                                          ? '${transactionItems[index]['productId']}'
                                          : '${products.first['id']}',
                                      isExpanded: true,
                                      decoration: InputDecoration(
                                        labelText: 'Product ${index + 1}',
                                      ),
                                      items: products
                                          .map(
                                            (product) => DropdownMenuItem(
                                              value: '${product['id']}',
                                              child: Text(
                                                '${product['name']} · stock ${product['stock']}',
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          )
                                          .toList(),
                                      onChanged: (value) => refresh(() {
                                        if (value == null) return;
                                        transactionItems[index]['productId'] =
                                            value;
                                        final product = products.firstWhere(
                                          (item) => item['id'] == value,
                                        );
                                        (transactionItems[index]['unitPrice']
                                                    as TextEditingController)
                                                .text =
                                            '${kind == 'sale' ? product['price'] : product['cost']}';
                                      }),
                                    ),
                                  ),
                                  if (transactionItems.length > 1)
                                    IconButton(
                                      tooltip: 'Remove product line',
                                      onPressed: () => refresh(() {
                                        final removed = transactionItems
                                            .removeAt(index);
                                        (removed['quantity']
                                                as TextEditingController)
                                            .dispose();
                                        (removed['unitPrice']
                                                as TextEditingController)
                                            .dispose();
                                        (removed['discount']
                                                as TextEditingController)
                                            .dispose();
                                      }),
                                      icon: const Icon(
                                        Icons.remove_circle_outline,
                                      ),
                                    ),
                                ],
                              ),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller:
                                          transactionItems[index]['quantity']
                                              as TextEditingController,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                            decimal: true,
                                          ),
                                      onChanged: (_) => refresh(() {}),
                                      decoration: const InputDecoration(
                                        labelText: 'Quantity',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller:
                                          transactionItems[index]['unitPrice']
                                              as TextEditingController,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                            decimal: true,
                                          ),
                                      onChanged: (_) => refresh(() {}),
                                      decoration: const InputDecoration(
                                        labelText: 'Unit price / cost',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller:
                                          transactionItems[index]['discount']
                                              as TextEditingController,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                            decimal: true,
                                          ),
                                      onChanged: (_) => refresh(() {}),
                                      decoration: const InputDecoration(
                                        labelText: 'Discount',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => refresh(() {
                          transactionItems.add(newScenarioLine());
                        }),
                        icon: const Icon(Icons.add),
                        label: const Text('Add product line'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue:
                          const [
                            'Cash',
                            'Bank',
                            'UPI',
                            'Credit',
                          ].contains(paymentMode)
                          ? paymentMode
                          : 'Credit',
                      decoration: const InputDecoration(
                        labelText: 'Payment mode',
                      ),
                      items: const ['Cash', 'Bank', 'UPI', 'Credit']
                          .map(
                            (mode) => DropdownMenuItem(
                              value: mode,
                              child: Text(mode),
                            ),
                          )
                          .toList(),
                      onChanged: (value) => refresh(() {
                        if (value != null) paymentMode = value;
                      }),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: paid,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => refresh(() {}),
                      decoration: const InputDecoration(labelText: 'Paid now'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final selected = await showDatePicker(
                          context: ctx,
                          initialDate: date,
                          firstDate: DateTime(1900),
                          lastDate: DateTime(2100),
                        );
                        if (selected != null) refresh(() => date = selected);
                      },
                      icon: const Icon(Icons.calendar_today_outlined),
                      label: Text('Date ${_date(date.toIso8601String())}'),
                    ),
                    if (preview != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Tax ${_money(preview.tax)} · Total ${_money(preview.total)} · Balance due ${_money(preview.total - (paidAmount ?? 0))}',
                        ),
                      ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          error!,
                          style: const TextStyle(color: Colors.red),
                        ),
                      ),
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Scenario documents are projected in accounting, stock, and party balances only. They are never posted as real invoices or payments.',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final paidValue = double.tryParse(paid.text.trim());
                  final inputLines = <TransactionLineInput>[];
                  for (final line in transactionItems) {
                    final q = double.tryParse(
                      (line['quantity'] as TextEditingController).text.trim(),
                    );
                    final p = double.tryParse(
                      (line['unitPrice'] as TextEditingController).text.trim(),
                    );
                    final d = double.tryParse(
                      (line['discount'] as TextEditingController).text.trim(),
                    );
                    if (q == null ||
                        p == null ||
                        d == null ||
                        !q.isFinite ||
                        !p.isFinite ||
                        !d.isFinite ||
                        q <= 0 ||
                        p < 0 ||
                        d < 0) {
                      refresh(
                        () => error = 'Check every product line quantity, price, and discount.',
                      );
                      return;
                    }
                    inputLines.add(
                      TransactionLineInput(
                        productId: '${line['productId']}',
                        quantity: q,
                        unitPrice: p,
                        discount: d,
                      ),
                    );
                  }
                  if (paidValue == null ||
                      !paidValue.isFinite ||
                      paidValue < 0) {
                    refresh(
                      () =>
                          error = 'Enter a valid non-negative payment amount.',
                    );
                    return;
                  }
                  if (paidValue > 0 && paymentMode == 'Credit') {
                    refresh(
                      () => error = 'Choose Cash, Bank, or UPI when recording money paid now.',
                    );
                    return;
                  }
                  try {
                    final voucher = buildScenarioTransaction(
                      data: data,
                      scenarioId: scenarioId,
                      voucherType: scenarioVoucherType,
                      input: TransactionInput(
                        kind: kind,
                        contactId: contactId,
                        productId: inputLines.first.productId,
                        quantity: inputLines.first.quantity,
                        unitPrice: inputLines.first.unitPrice,
                        paid: paidValue,
                        createdAt: date,
                        actor: '${currentUser['username'] ?? 'Owner'}',
                        lines: inputLines,
                        paymentMode: paymentMode,
                        dueDate: dueDate.isBefore(date)
                            ? date.add(const Duration(days: 30))
                            : dueDate,
                        businessGstin: businessGstin,
                        enforceCreditLimit: false,
                      ),
                      id: id ?? _id(),
                      excludeVoucherId: id,
                    );
                    if (existing != null) {
                      voucher['active'] = existing['active'] != false;
                      voucher['createdAt'] = existing['createdAt'];
                    }
                    Navigator.pop(ctx, voucher);
                  } on FormatException catch (caught) {
                    refresh(() => error = caught.message);
                  }
                },
                child: const Text('Save projection'),
              ),
            ],
          );
        },
      ),
    );
    for (final line in transactionItems) {
      (line['quantity'] as TextEditingController).dispose();
      (line['unitPrice'] as TextEditingController).dispose();
      (line['discount'] as TextEditingController).dispose();
    }
    paid.dispose();
    if (result == null || !mounted) return;
    final draft = _draft();
    final records = draft['scenarioVouchers'] as List;
    final index = records.indexWhere((voucher) => voucher['id'] == id);
    result['updatedAt'] = DateTime.now().toIso8601String();
    if (index < 0) {
      records.insert(0, result);
    } else {
      records[index] = result;
    }
    await _commit(
      draft,
      action: existing == null
          ? 'Scenario transaction created'
          : 'Scenario transaction edited',
      detail:
          '${scenario['name']} · ${result['reference']} · ${result['documentType']}',
    );
  }

  Future<void> _editScenarioSettlement(String scenarioId, [String? id]) async {
    if (!_can('settings')) {
      _notice('Your account cannot manage scenario entries.');
      return;
    }
    final scenario = (data['scenarios'] as List? ?? const [])
        .whereType<Map>()
        .where((record) => '${record['id'] ?? ''}' == scenarioId)
        .firstOrNull;
    if (scenario == null || scenario['active'] == false) {
      _notice('Activate the scenario before editing its entries.');
      return;
    }
    final existing = (data['scenarioVouchers'] as List? ?? const [])
        .whereType<Map>()
        .where((record) => '${record['id'] ?? ''}' == (id ?? ''))
        .firstOrNull;
    final enabledTypes = (scenario['includedVoucherTypes'] as List? ?? const [])
        .map((type) => '$type')
        .where((type) => const ['Optional', 'Memorandum'].contains(type))
        .toList();
    if (enabledTypes.isEmpty) {
      _notice(
        'Enable Optional or Memorandum in this scenario before adding receipt or payment projections.',
      );
      return;
    }
    var voucherType = enabledTypes.contains(existing?['voucherType'])
        ? '${existing?['voucherType']}'
        : enabledTypes.first;
    final availableKinds = <String>[
      if ((data['contacts'] as List? ?? const []).whereType<Map>().any(
        (contact) => contact['type'] == 'Customer',
      ))
        'receipt',
      if ((data['contacts'] as List? ?? const []).whereType<Map>().any(
        (contact) => contact['type'] == 'Supplier',
      ))
        'payment',
    ];
    if (availableKinds.isEmpty) {
      _notice('Add a customer or supplier before creating a projection.');
      return;
    }
    var kind = existing?['documentType'] == 'Payment' ? 'payment' : 'receipt';
    if (!availableKinds.contains(kind)) kind = availableKinds.first;
    var contacts = (data['contacts'] as List? ?? const [])
        .whereType<Map>()
        .where(
          (contact) =>
              contact['type'] == (kind == 'receipt' ? 'Customer' : 'Supplier'),
        )
        .toList();
    final existingPayment = existing?['payment'] as Map?;
    final existingInput = existing?['settlementInput'] as Map?;
    var contactId = '${existingPayment?['contactId'] ?? contacts.first['id']}';
    var selectedInvoiceIds =
        (existingInput?['selectedInvoiceIds'] as List? ?? const [])
            .map((invoiceId) => '$invoiceId')
            .toSet();
    var restrictToSelection = existingInput?['restrictToSelection'] == true;
    final amount = TextEditingController(
      text: '${existingPayment?['amount'] ?? ''}',
    );
    var paymentMode = '${existingPayment?['paymentMode'] ?? 'Cash'}';
    var date =
        DateTime.tryParse('${existing?['date'] ?? ''}') ?? DateTime.now();
    String? error;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          contacts = (data['contacts'] as List? ?? const [])
              .whereType<Map>()
              .where(
                (contact) =>
                    contact['type'] ==
                    (kind == 'receipt' ? 'Customer' : 'Supplier'),
              )
              .toList();
          if (!contacts.any((contact) => contact['id'] == contactId)) {
            contactId = '${contacts.first['id']}';
          }
          return AlertDialog(
            title: Text(
              existing == null
                  ? 'Add scenario receipt / payment'
                  : 'Edit scenario receipt / payment',
            ),
            content: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: voucherType,
                    decoration: const InputDecoration(
                      labelText: 'Scenario voucher type',
                    ),
                    items: enabledTypes
                        .map(
                          (type) =>
                              DropdownMenuItem(value: type, child: Text(type)),
                        )
                        .toList(),
                    onChanged: (value) => refresh(() {
                      if (value != null) voucherType = value;
                    }),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: kind,
                    decoration: const InputDecoration(labelText: 'Voucher'),
                    items: availableKinds
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(
                              value == 'receipt' ? 'Receipt' : 'Payment',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => refresh(() {
                      if (value == null) return;
                      kind = value;
                      selectedInvoiceIds.clear();
                      restrictToSelection = false;
                      contacts = (data['contacts'] as List? ?? const [])
                          .whereType<Map>()
                          .where(
                            (contact) =>
                                contact['type'] ==
                                (kind == 'receipt' ? 'Customer' : 'Supplier'),
                          )
                          .toList();
                      contactId = '${contacts.first['id']}';
                    }),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: contactId,
                    decoration: InputDecoration(
                      labelText: kind == 'receipt' ? 'Customer' : 'Supplier',
                    ),
                    items: contacts
                        .map(
                          (contact) => DropdownMenuItem(
                            value: '${contact['id']}',
                            child: Text('${contact['name']}'),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => refresh(() {
                      if (value != null) {
                        contactId = value;
                        selectedInvoiceIds.clear();
                        restrictToSelection = false;
                      }
                    }),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Amount'),
                  ),
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        try {
                          final projected = scenarioWorkspaceView(
                            data,
                            scenarioId,
                            through: date,
                            excludeVoucherId: id,
                          );
                          final invoices =
                              (projected[kind == 'receipt'
                                              ? 'sales'
                                              : 'purchases']
                                          as List? ??
                                      const [])
                                  .whereType<Map>()
                                  .where((invoice) {
                                    final remaining = baseInvoiceOutstanding(
                                      invoice,
                                    );
                                    final invoiceDate = DateTime.tryParse(
                                      '${invoice['date'] ?? ''}',
                                    );
                                    return invoice['contactId'] == contactId &&
                                        invoice['legacyImported'] != true &&
                                        invoiceDate != null &&
                                        !invoiceDate.isAfter(
                                          DateTime(
                                            date.year,
                                            date.month,
                                            date.day,
                                            23,
                                            59,
                                            59,
                                            999,
                                          ),
                                        ) &&
                                        remaining > 0;
                                  })
                                  .toList()
                                ..sort(
                                  (a, b) => '${a['date'] ?? ''}'.compareTo(
                                    '${b['date'] ?? ''}',
                                  ),
                                );
                          final invoiceIds = invoices
                              .map((invoice) => '${invoice['id']}')
                              .toSet();
                          final draftSelected = selectedInvoiceIds.intersection(
                            invoiceIds,
                          );
                          var selectionError = '';
                          final choice = await showDialog<Map<String, dynamic>>(
                            context: ctx,
                            builder: (selectionContext) => StatefulBuilder(
                              builder: (selectionContext, selectionRefresh) => AlertDialog(
                                title: const Text('Allocate to invoices'),
                                content: SizedBox(
                                  width: 480,
                                  height: 340,
                                  child: Column(
                                    children: [
                                      const Text(
                                        'Select one or more open invoices. A remaining amount stays as an advance.',
                                      ),
                                      const SizedBox(height: 8),
                                      Expanded(
                                        child: invoices.isEmpty
                                            ? const Center(
                                                child: Text(
                                                  'No open invoices for this party. The payment will remain an advance.',
                                                ),
                                              )
                                            : ListView(
                                                children: [
                                                  for (final invoice
                                                      in invoices)
                                                    CheckboxListTile(
                                                      value: draftSelected
                                                          .contains(
                                                            '${invoice['id']}',
                                                          ),
                                                      title: Text(
                                                        '${invoice['number'] ?? 'Invoice'}',
                                                      ),
                                                      subtitle: Text(
                                                        'Due ${_money(baseInvoiceOutstanding(invoice))} · ${_date('${invoice['date']}')}',
                                                      ),
                                                      onChanged: (value) =>
                                                          selectionRefresh(() {
                                                            final invoiceId =
                                                                '${invoice['id']}';
                                                            if (value == true) {
                                                              draftSelected.add(
                                                                invoiceId,
                                                              );
                                                            } else {
                                                              draftSelected
                                                                  .remove(
                                                                    invoiceId,
                                                                  );
                                                            }
                                                          }),
                                                    ),
                                                ],
                                              ),
                                      ),
                                      if (selectionError.isNotEmpty)
                                        Text(
                                          selectionError,
                                          style: const TextStyle(
                                            color: Colors.red,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(selectionContext),
                                    child: const Text('Cancel'),
                                  ),
                                  TextButton(
                                    onPressed: () => Navigator.pop(
                                      selectionContext,
                                      {'restrict': false, 'ids': <String>[]},
                                    ),
                                    child: const Text('Use oldest-first'),
                                  ),
                                  FilledButton(
                                    onPressed: () {
                                      if (draftSelected.isEmpty) {
                                        selectionRefresh(() {
                                          selectionError = 'Select invoices or choose oldest-first.';
                                        });
                                        return;
                                      }
                                      Navigator.pop(selectionContext, {
                                        'restrict': true,
                                        'ids': draftSelected.toList(),
                                      });
                                    },
                                    child: const Text('Use selected'),
                                  ),
                                ],
                              ),
                            ),
                          );
                          if (choice != null) {
                            refresh(() {
                              restrictToSelection = choice['restrict'] == true;
                              selectedInvoiceIds =
                                  (choice['ids'] as List? ?? const [])
                                      .map((invoiceId) => '$invoiceId')
                                      .toSet();
                            });
                          }
                        } on FormatException catch (caught) {
                          refresh(() => error = caught.message);
                        }
                      },
                      icon: const Icon(Icons.checklist_outlined),
                      label: Text(
                        restrictToSelection
                            ? '${selectedInvoiceIds.length} invoices selected'
                            : 'Choose invoices (optional)',
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue:
                        const ['Cash', 'Bank', 'UPI'].contains(paymentMode)
                        ? paymentMode
                        : 'Cash',
                    decoration: const InputDecoration(
                      labelText: 'Payment mode',
                    ),
                    items: const ['Cash', 'Bank', 'UPI']
                        .map(
                          (mode) =>
                              DropdownMenuItem(value: mode, child: Text(mode)),
                        )
                        .toList(),
                    onChanged: (value) => refresh(() {
                      if (value != null) paymentMode = value;
                    }),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final selected = await showDatePicker(
                        context: ctx,
                        initialDate: date,
                        firstDate: DateTime(1900),
                        lastDate: DateTime(2100),
                      );
                      if (selected != null) {
                        refresh(() {
                          date = selected;
                          selectedInvoiceIds.clear();
                          restrictToSelection = false;
                        });
                      }
                    },
                    icon: const Icon(Icons.calendar_today_outlined),
                    label: Text('Date ${_date(date.toIso8601String())}'),
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        error!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  const Text(
                    'The settlement is allocated to the projected party balance and affects only this scenario.',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final amountValue = double.tryParse(amount.text.trim());
                  if (amountValue == null ||
                      !amountValue.isFinite ||
                      amountValue <= 0) {
                    refresh(
                      () => error = 'Enter a valid amount greater than zero.',
                    );
                    return;
                  }
                  try {
                    final voucher = buildScenarioSettlement(
                      data: data,
                      scenarioId: scenarioId,
                      voucherType: voucherType,
                      kind: kind,
                      contactId: contactId,
                      amount: amountValue,
                      paymentMode: paymentMode,
                      date: date,
                      actor: '${currentUser['username'] ?? 'Owner'}',
                      id: id ?? _id(),
                      selectedInvoiceIds: selectedInvoiceIds,
                      restrictToSelection: restrictToSelection,
                      excludeVoucherId: id,
                    );
                    if (existing != null) {
                      voucher['active'] = existing['active'] != false;
                      voucher['createdAt'] = existing['createdAt'];
                    }
                    Navigator.pop(ctx, voucher);
                  } on FormatException catch (caught) {
                    refresh(() => error = caught.message);
                  }
                },
                child: const Text('Save projection'),
              ),
            ],
          );
        },
      ),
    );
    amount.dispose();
    if (result == null || !mounted) return;
    final draft = _draft();
    final records = draft['scenarioVouchers'] as List;
    final index = records.indexWhere((voucher) => voucher['id'] == id);
    result['updatedAt'] = DateTime.now().toIso8601String();
    if (index < 0) {
      records.insert(0, result);
    } else {
      records[index] = result;
    }
    await _commit(
      draft,
      action: existing == null
          ? 'Scenario settlement created'
          : 'Scenario settlement edited',
      detail:
          '${scenario['name']} · ${result['reference']} · ${result['documentType']}',
    );
  }

  Future<void> _editScenarioVoucher(String scenarioId, [String? id]) async {
    if (!_can('settings')) {
      _notice('Your account cannot manage scenario entries.');
      return;
    }
    final scenario = (data['scenarios'] as List? ?? const [])
        .whereType<Map>()
        .where((record) => '${record['id']}' == scenarioId)
        .firstOrNull;
    if (scenario == null || scenario['active'] == false) {
      _notice('Activate the scenario before editing its entries.');
      return;
    }
    final existing = (data['scenarioVouchers'] as List? ?? const [])
        .whereType<Map>()
        .where((record) => '${record['id'] ?? ''}' == (id ?? ''))
        .firstOrNull;
    final accounts = chartOfAccounts(data).keys.toList()..sort();
    if (accounts.length < 2) {
      _notice('Add at least two ledger accounts before creating an entry.');
      return;
    }
    final reference = TextEditingController(
      text: '${existing?['reference'] ?? ''}',
    );
    final lines = <Map<String, dynamic>>[];
    final priorEntries = (existing?['entries'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    if (priorEntries.any(
      (entry) => !accounts.contains('${entry['account'] ?? ''}'),
    )) {
      _notice(
        'A scenario entry uses an account that is no longer in the chart. Restore that account before editing this entry.',
      );
      reference.dispose();
      return;
    }
    if (priorEntries.isEmpty) {
      for (var index = 0; index < 2; index++) {
        lines.add({
          'account': accounts[index],
          'debit': TextEditingController(),
          'credit': TextEditingController(),
        });
      }
    } else {
      for (final entry in priorEntries) {
        final account = '${entry['account'] ?? ''}';
        lines.add({
          'account': accounts.contains(account) ? account : accounts.first,
          'debit': TextEditingController(text: '${entry['debit'] ?? ''}'),
          'credit': TextEditingController(text: '${entry['credit'] ?? ''}'),
        });
      }
    }
    final includedTypes =
        (scenario['includedVoucherTypes'] as List? ?? const [])
            .map((type) => '$type')
            .toSet();
    var selectedType = scenarioVoucherTypes.contains(existing?['voucherType'])
        ? '${existing?['voucherType']}'
        : includedTypes.isNotEmpty
        ? scenarioVoucherTypes.firstWhere(includedTypes.contains)
        : scenarioVoucherTypes.first;
    var date =
        DateTime.tryParse('${existing?['date'] ?? ''}') ?? DateTime.now();
    var applicableUntil =
        DateTime.tryParse('${existing?['applicableUntil'] ?? ''}') ?? date;
    String? error;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text(
            existing == null ? 'Add scenario entry' : 'Edit scenario entry',
          ),
          content: SizedBox(
            width: 760,
            height: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: reference,
                    decoration: const InputDecoration(
                      labelText: 'Description / reference',
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: selectedType,
                    decoration: const InputDecoration(
                      labelText: 'Voucher type',
                    ),
                    items: scenarioVoucherTypes
                        .map(
                          (type) =>
                              DropdownMenuItem(value: type, child: Text(type)),
                        )
                        .toList(),
                    onChanged: (value) =>
                        refresh(() => selectedType = value ?? selectedType),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final selected = await showDatePicker(
                              context: ctx,
                              initialDate: date,
                              firstDate: DateTime(1900),
                              lastDate: DateTime(2100),
                            );
                            if (selected != null) {
                              refresh(() {
                                date = selected;
                                if (applicableUntil.isBefore(date)) {
                                  applicableUntil = date;
                                }
                              });
                            }
                          },
                          child: Text('Date ${_date(date.toIso8601String())}'),
                        ),
                      ),
                      if (selectedType == 'Reversing Journal') ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () async {
                              final selected = await showDatePicker(
                                context: ctx,
                                initialDate: applicableUntil.isBefore(date)
                                    ? date
                                    : applicableUntil,
                                firstDate: date,
                                lastDate: DateTime(2100),
                              );
                              if (selected != null) {
                                refresh(() => applicableUntil = selected);
                              }
                            },
                            child: Text(
                              'Applicable through ${_date(applicableUntil.toIso8601String())}',
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  for (var index = 0; index < lines.length; index++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 5,
                            child: DropdownButtonFormField<String>(
                              initialValue: lines[index]['account'] as String,
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: 'Account ${index + 1}',
                              ),
                              items: accounts
                                  .map(
                                    (account) => DropdownMenuItem(
                                      value: account,
                                      child: Text(
                                        account,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (value) => refresh(() {
                                if (value != null) {
                                  lines[index]['account'] = value;
                                }
                              }),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller:
                                  lines[index]['debit']
                                      as TextEditingController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Debit',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller:
                                  lines[index]['credit']
                                      as TextEditingController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Credit',
                              ),
                            ),
                          ),
                          if (lines.length > 2)
                            IconButton(
                              tooltip: 'Remove line',
                              onPressed: () => refresh(() {
                                final removed = lines.removeAt(index);
                                (removed['debit'] as TextEditingController)
                                    .dispose();
                                (removed['credit'] as TextEditingController)
                                    .dispose();
                              }),
                              icon: const Icon(Icons.remove_circle_outline),
                            ),
                        ],
                      ),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => refresh(
                        () => lines.add({
                          'account': accounts.first,
                          'debit': TextEditingController(),
                          'credit': TextEditingController(),
                        }),
                      ),
                      icon: const Icon(Icons.add),
                      label: const Text('Add journal line'),
                    ),
                  ),
                  if (error != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        error!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Scenario entries must balance. They affect only scenario reports and never post to actual books.',
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                try {
                  final voucher = buildScenarioVoucher(
                    data: data,
                    scenarioId: scenarioId,
                    voucherType: selectedType,
                    reference: reference.text,
                    date: date,
                    applicableUntil: selectedType == 'Reversing Journal'
                        ? applicableUntil
                        : null,
                    entries: [
                      for (final line in lines)
                        {
                          'account': line['account'],
                          'debit':
                              double.tryParse(
                                (line['debit'] as TextEditingController).text
                                    .trim(),
                              ) ??
                              double.nan,
                          'credit':
                              double.tryParse(
                                (line['credit'] as TextEditingController).text
                                    .trim(),
                              ) ??
                              double.nan,
                        },
                    ],
                    actor: '${currentUser['username'] ?? 'Owner'}',
                    id: id ?? _id(),
                  );
                  if (existing != null) {
                    voucher['active'] = existing['active'] != false;
                    voucher['createdAt'] = existing['createdAt'];
                  }
                  Navigator.pop(ctx, voucher);
                } on FormatException catch (caught) {
                  refresh(() => error = caught.message);
                }
              },
              child: const Text('Save entry'),
            ),
          ],
        ),
      ),
    );
    reference.dispose();
    for (final line in lines) {
      (line['debit'] as TextEditingController).dispose();
      (line['credit'] as TextEditingController).dispose();
    }
    if (result == null || !mounted) return;
    final draft = _draft();
    final records = draft['scenarioVouchers'] as List;
    final index = records.indexWhere((voucher) => voucher['id'] == id);
    result['updatedAt'] = DateTime.now().toIso8601String();
    if (index < 0) {
      records.insert(0, result);
    } else {
      records[index] = result;
    }
    await _commit(
      draft,
      action: existing == null
          ? 'Scenario entry created'
          : 'Scenario entry edited',
      detail:
          '${scenario['name']} · ${result['reference']} · ${result['voucherType']}',
    );
  }

  Future<void> _manageGstRegistrations() async {
    if (!_can('settings')) {
      _notice('Your account cannot manage GST registrations.');
      return;
    }
    while (mounted) {
      if (!mounted) return;
      final business = data['business'] as Map;
      final registrations = gstRegistrationsForBusiness(business);
      final action = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('GST registrations'),
          content: SizedBox(
            width: 520,
            height: 360,
            child: registrations.isEmpty
                ? const Center(
                    child: Text('Add a GSTIN in Business profile first.'),
                  )
                : ListView(
                    children: [
                      for (final registration in registrations)
                        ListTile(
                          title: Text('${registration['name']}'),
                          subtitle: Text(
                            '${registration['gstin']} · State ${registration['gstState']}${registration['primary'] == true ? ' · Primary' : ''}',
                          ),
                          trailing: registration['primary'] == true
                              ? const Icon(Icons.lock_outline, color: muted)
                              : Wrap(
                                  children: [
                                    IconButton(
                                      tooltip: 'Edit branch',
                                      onPressed: () => Navigator.pop(ctx, {
                                        'action': 'edit',
                                        'registration': registration,
                                      }),
                                      icon: const Icon(Icons.edit_outlined),
                                    ),
                                    IconButton(
                                      tooltip: 'Remove branch',
                                      onPressed: () => Navigator.pop(ctx, {
                                        'action': 'remove',
                                        'registration': registration,
                                      }),
                                      icon: const Icon(Icons.delete_outline),
                                    ),
                                  ],
                                ),
                        ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, {'action': 'add'}),
              icon: const Icon(Icons.add),
              label: const Text('Add branch GSTIN'),
            ),
          ],
        ),
      );
      if (action == null || !mounted) return;
      if (action['action'] == 'add' || action['action'] == 'edit') {
        await _editGstRegistration(
          action['registration'] is Map
              ? Map<String, dynamic>.from(action['registration'] as Map)
              : null,
        );
        continue;
      }
      if (action['action'] == 'remove') {
        final registration = Map<String, dynamic>.from(
          action['registration'] as Map,
        );
        final used = [
          ...data['sales'],
          ...data['purchases'],
          ...(data['orders'] as List? ?? const []),
          ...(data['quotations'] as List? ?? const []),
          ...(data['proformas'] as List? ?? const []),
        ].any((record) => record['businessGstin'] == registration['gstin']);
        if (used) {
          _notice(
            'This GSTIN is used by saved documents, so it cannot be removed.',
          );
          continue;
        }
        if (!await _confirmDelete('Remove ${registration['gstin']}?')) {
          continue;
        }
        final draft = _draft();
        final updatedBusiness = (draft['business'] as Map)
            .cast<String, dynamic>();
        (updatedBusiness['gstRegistrations'] as List? ?? <dynamic>[])
            .removeWhere((branch) => branch['id'] == registration['id']);
        updatedBusiness.putIfAbsent('gstRegistrations', () => <dynamic>[]);
        draft['business'] = updatedBusiness;
        await _commit(
          draft,
          action: 'GST branch registration removed',
          detail: '${registration['name']} · ${registration['gstin']}',
        );
      }
    }
  }

  Future<void> _editGstRegistration([Map<String, dynamic>? existing]) async {
    final values = await _fieldsDialog(
      existing == null ? 'Add branch GSTIN' : 'Edit branch GSTIN',
      [
        ('name', 'Branch name'),
        ('gstin', 'GSTIN'),
        ('gstState', 'GST state code'),
        ('address', 'Branch address'),
        ('location', 'Branch city/location'),
        ('pincode', 'Branch PIN code'),
      ],
      initial: existing,
    );
    if (values == null) return;
    final gstin = values['gstin']!.trim().toUpperCase();
    final state = values['gstState']!.trim();
    if (values['name']!.trim().isEmpty || !isValidGstin(gstin)) {
      _notice('Enter a branch name and a valid 15-character GSTIN.');
      return;
    }
    if (!RegExp(r'^\d{2}$').hasMatch(state) || state != gstin.substring(0, 2)) {
      _notice('The state code must match the first two digits of this GSTIN.');
      return;
    }
    final duplicate = gstRegistrationsForBusiness(data['business'] as Map).any(
      (registration) =>
          registration['gstin'] == gstin &&
          registration['id'] != existing?['id'],
    );
    if (duplicate) {
      _notice('That GSTIN is already saved for this business.');
      return;
    }
    final draft = _draft();
    final business = (draft['business'] as Map).cast<String, dynamic>();
    final registrations = (business['gstRegistrations'] as List? ?? <dynamic>[])
        .cast<Map>();
    final branch = <String, dynamic>{
      'id': existing?['id'] ?? _id(),
      'name': values['name']!.trim(),
      'gstin': gstin,
      'gstState': state,
      'address': values['address']!.trim(),
      'location': values['location']!.trim(),
      'pincode': values['pincode']!.trim(),
    };
    if (existing == null) {
      registrations.add(branch);
    } else {
      final index = registrations.indexWhere(
        (item) => item['id'] == existing['id'],
      );
      if (index < 0) {
        _notice('This branch registration no longer exists.');
        return;
      }
      registrations[index] = branch;
    }
    business['gstRegistrations'] = registrations;
    draft['business'] = business;
    await _commit(
      draft,
      action: existing == null
          ? 'GST branch registration added'
          : 'GST branch registration edited',
      detail: '${branch['name']} · $gstin',
    );
  }

  Future<void> _manageLocalSync() async {
    if (!_can('settings')) {
      _notice('Your account cannot manage device sync.');
      return;
    }
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sync devices on the same network'),
        content: const Text(
          'Sync uses an encrypted local Wi-Fi connection. Keep both devices on the same trusted network. Sync history stays inside the encrypted workspace.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          if (_syncServer != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'stop'),
              child: const Text('Stop sharing'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'peers'),
            child: const Text('Saved devices'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(ctx, 'join'),
            child: const Text('Join a device'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'host'),
            child: Text(
              _syncServer == null ? 'Share this device' : 'Show pairing code',
            ),
          ),
        ],
      ),
    );
    if (action == null || !mounted) return;
    if (action == 'stop') {
      await _stopSyncServer();
      if (mounted) _notice('Device sharing stopped.');
      return;
    }
    if (action == 'peers') {
      await _manageSyncPeers();
      return;
    }
    if (action == 'host') {
      try {
        await _ensureSyncMetadata();
        await _startSyncServer();
        final pairing = await _syncServer!.pairing();
        if (!mounted) return;
        final code = pairing.toCode();
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('This device is ready to sync'),
            content: SizedBox(
              width: 540,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'On the other device, choose “Join a device” and paste this pairing code.',
                  ),
                  const SizedBox(height: 12),
                  Center(child: _PairingQrCode(code: code)),
                  const SizedBox(height: 12),
                  SelectableText(code, style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 10),
                  const Text(
                    'Keep Aangan open and unlocked. Sharing stops when this workspace locks.',
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: code));
                  if (ctx.mounted) Navigator.pop(ctx);
                  _notice('Pairing code copied. Treat it like a password.');
                },
                child: const Text('Copy code'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Done'),
              ),
            ],
          ),
        );
      } catch (error) {
        await _stopSyncServer();
        if (mounted) _notice('Could not start device sharing. $error');
      }
      return;
    }
    if (action == 'join') {
      final controller = TextEditingController();
      final code = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Join a paired device'),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: controller,
                  minLines: 3,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    labelText: 'Paste the pairing code',
                  ),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () async {
                    final image = await openFile(
                      acceptedTypeGroups: const [
                        XTypeGroup(
                          label: 'QR code image',
                          extensions: ['png', 'jpg', 'jpeg', 'bmp', 'webp'],
                        ),
                      ],
                    );
                    if (image == null) return;
                    try {
                      if (await image.length() > 20 * 1024 * 1024) {
                        throw const FormatException(
                          'Choose an image smaller than 20 MB.',
                        );
                      }
                      final scanned = decodeQrImage(await image.readAsBytes());
                      SyncPairing.fromCode(scanned);
                      controller.text = scanned;
                      if (ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Pairing QR read. Review it, then connect.',
                            ),
                          ),
                        );
                      }
                    } on FormatException catch (error) {
                      if (ctx.mounted) {
                        ScaffoldMessenger.of(
                          ctx,
                        ).showSnackBar(SnackBar(content: Text(error.message)));
                      }
                    } catch (error) {
                      if (ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Could not read this QR image. $error',
                            ),
                          ),
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Scan QR from image'),
                ),
                const Text(
                  'The QR contains a private sync key. Only connect to a device you trust.',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: const Text('Connect'),
            ),
          ],
        ),
      );
      controller.dispose();
      if (code == null || code.isEmpty || !mounted) return;
      try {
        await _ensureSyncMetadata();
        if (!mounted) return;
        final pairing = SyncPairing.fromCode(code);
        var rememberDevice = false;
        final approved = await showDialog<bool>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, refresh) => AlertDialog(
              title: const Text('Connect to this device?'),
              content: SizedBox(
                width: 480,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'This will exchange encrypted business changes with '
                      '${pairing.uri.host}:${pairing.uri.port} on your local network. '
                      'Continue only if you trust the device that shared this code.',
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: rememberDevice,
                      onChanged: (value) =>
                          refresh(() => rememberDevice = value ?? false),
                      title: const Text('Remember this device'),
                      subtitle: const Text(
                        'Sync automatically every 2 minutes while this workspace is unlocked.',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Connect and sync'),
                ),
              ],
            ),
          ),
        );
        if (approved != true || !mounted) return;
        if (_syncBusy) {
          _notice('A device sync is already running. Try again shortly.');
          return;
        }
        _syncBusy = true;
        final result = await synchronizeWithPair(
          pairing: pairing,
          localData: data,
          save: (incoming) async {
            if (workspace == null) {
              throw StateError('Workspace is unavailable.');
            }
            final merged = mergeSyncSnapshotWithCurrent(
              current: data,
              snapshot: incoming,
            );
            await workspace!.save(merged);
            data = merged;
            if (mounted) setState(() {});
          },
        );
        _syncBusy = false;
        final latest = mergeSyncSnapshotWithCurrent(
          current: data,
          snapshot: result.data,
        );
        if (rememberDevice) {
          final peers = (latest['syncPeers'] as List? ?? const [])
              .whereType<Map>()
              .map((peer) => Map<String, dynamic>.from(peer))
              .toList();
          final existing = peers.indexWhere(
            (peer) => '${peer['deviceId']}' == pairing.hostDeviceId,
          );
          final savedPeer = <String, dynamic>{
            'deviceId': pairing.hostDeviceId,
            'name': '${pairing.uri.host}:${pairing.uri.port}',
            'pairingCode': pairing.toCode(),
            'autoSync': true,
            'lastSyncAt': DateTime.now().toIso8601String(),
            'lastError': '',
          };
          if (existing < 0) {
            peers.add(savedPeer);
          } else {
            peers[existing] = savedPeer;
          }
          latest['syncPeers'] = peers;
        }
        _appendSyncAudit(
          latest,
          'Sent ${result.sent}, received ${result.received}; ${result.conflicts} conflicts.',
        );
        await workspace!.save(latest);
        data = latest;
        if (mounted) setState(() {});
        if (mounted) {
          _notice(
            'Sync complete · ${result.sent} sent · ${result.received} received · ${result.conflicts} conflicts to review.',
          );
        }
      } catch (error) {
        _syncBusy = false;
        if (mounted) {
          _notice(
            'Device sync failed. Check both devices are on the same network. $error',
          );
        }
      }
    }
  }

  Future<void> _manageSyncPeers() async {
    final peers = (data['syncPeers'] as List? ?? const [])
        .whereType<Map>()
        .map((peer) => Map<String, dynamic>.from(peer))
        .toList();
    final updated = await showDialog<List<Map<String, dynamic>>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('Saved sync devices'),
          content: SizedBox(
            width: 560,
            height: 360,
            child: peers.isEmpty
                ? const Center(child: Text('No saved devices yet.'))
                : ListView.builder(
                    itemCount: peers.length,
                    itemBuilder: (ctx, index) {
                      final peer = peers[index];
                      final error = '${peer['lastError'] ?? ''}';
                      return ListTile(
                        title: Text('${peer['name'] ?? peer['deviceId']}'),
                        subtitle: Text(
                          error.isEmpty
                              ? 'Last sync: ${peer['lastSyncAt'] ?? 'Not yet'}'
                              : 'Sync issue: $error',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        leading: Switch(
                          value: peer['autoSync'] == true,
                          onChanged: (value) => refresh(() {
                            peer['autoSync'] = value;
                          }),
                        ),
                        trailing: IconButton(
                          tooltip: 'Forget device',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => refresh(() => peers.removeAt(index)),
                        ),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, peers),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (updated == null || !mounted || workspace == null) return;
    final draft = _draft();
    draft['syncPeers'] = updated;
    await _commit(
      draft,
      action: 'Sync devices updated',
      detail: '${updated.length} devices saved',
    );
  }

  Future<void> _ensureSyncMetadata() async {
    final deviceId = '${data['syncDeviceId'] ?? ''}';
    final events = (data['syncEvents'] as List? ?? const []);
    final needsSeed =
        events.isEmpty &&
        syncEntityCollections.any(
          (collection) => collection == 'businessProfile'
              ? (data['business'] as Map? ?? const {}).isNotEmpty
              : (data[collection] as List? ?? const []).isNotEmpty,
        );
    if (deviceId.isNotEmpty && !needsSeed) return;
    if (workspace == null) throw StateError('Workspace is unavailable.');
    final draft = _draft();
    final localDeviceId = deviceId.isNotEmpty ? deviceId : _id();
    draft['syncDeviceId'] = localDeviceId;
    draft.putIfAbsent('syncSequence', () => 0);
    draft.putIfAbsent('syncEvents', () => <dynamic>[]);
    draft.putIfAbsent('syncVersions', () => <String, dynamic>{});
    draft.putIfAbsent('syncTombstones', () => <String, dynamic>{});
    draft.putIfAbsent('syncConflicts', () => <dynamic>[]);
    draft.putIfAbsent('syncResolutions', () => <dynamic>[]);
    if (needsSeed) {
      final baseline = {
        for (final collection in syncEntityCollections) collection: <dynamic>[],
      };
      appendSyncChanges(
        before: baseline,
        after: draft,
        deviceId: localDeviceId,
        changedAt: DateTime.now(),
      );
    }
    await workspace!.save(draft);
    data = draft;
    if (mounted) setState(() {});
  }

  void _appendSyncAudit(Map<String, dynamic> target, String detail) {
    target.putIfAbsent('audit', () => <dynamic>[]);
    final changes = summarizeAuditChanges(data, target);
    (target['audit'] as List).insert(0, {
      'action': 'Device sync',
      'detail': detail,
      'changes': changes,
      'at': DateTime.now().toIso8601String(),
      'user': currentUser['username'] ?? 'Owner',
    });
  }

  Future<void> _showSyncConflicts() async {
    while (true) {
      if (!mounted) return;
      final conflicts = (data['syncConflicts'] as List? ?? const [])
          .whereType<Map>()
          .where((conflict) => conflict['reviewedAt'] == null)
          .toList();
      if (conflicts.isEmpty) {
        _notice('There are no sync conflicts waiting for review.');
        return;
      }
      final choice = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('${conflicts.length} sync conflicts'),
          content: SizedBox(
            width: 650,
            height: 500,
            child: ListView.separated(
              itemCount: conflicts.length,
              separatorBuilder: (_, _) => const Divider(height: 18),
              itemBuilder: (ctx, index) {
                final conflict = conflicts[index];
                final event = conflict['event'] as Map? ?? const {};
                final collection = '${conflict['collection']}';
                final entityId = '${conflict['entityId']}';
                final current = collection == 'businessProfile'
                    ? data['business']
                    : (data[collection] as List? ?? const [])
                          .whereType<Map>()
                          .where((record) => '${record['id']}' == entityId)
                          .firstOrNull;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$collection · $entityId',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${conflict['reason']} · device ${conflict['deviceId']}',
                    ),
                    const SizedBox(height: 6),
                    SelectableText('Current: ${jsonEncode(current)}'),
                    SelectableText(
                      'Incoming: ${jsonEncode(event['payload'] ?? event['operation'])}',
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: () => Navigator.pop(ctx, {
                            'conflictId': '${conflict['id']}',
                            'useIncoming': false,
                          }),
                          child: const Text('Keep current'),
                        ),
                        FilledButton.tonal(
                          onPressed: () => Navigator.pop(ctx, {
                            'conflictId': '${conflict['id']}',
                            'useIncoming': true,
                          }),
                          child: const Text('Use incoming'),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      await _resolveSyncConflict(
        '${choice['conflictId']}',
        useIncoming: choice['useIncoming'] == true,
      );
    }
  }

  Future<void> _resolveSyncConflict(
    String conflictId, {
    required bool useIncoming,
  }) async {
    final draft = _draft();
    final conflict = (draft['syncConflicts'] as List? ?? const [])
        .whereType<Map>()
        .where((entry) => '${entry['id']}' == conflictId)
        .firstOrNull;
    if (conflict == null) return;
    final collection = '${conflict['collection'] ?? ''}';
    final entityId = '${conflict['entityId'] ?? ''}';
    if (!syncEntityCollections.contains(collection) ||
        collection == 'syncResolutions' ||
        entityId.isEmpty) {
      _notice('This sync conflict cannot be resolved safely.');
      return;
    }
    final event = conflict['event'] as Map? ?? const {};
    final incomingPayload = event['payload'];
    late String operation;
    Map<String, dynamic>? payload;
    if (useIncoming) {
      operation = '${event['operation'] ?? ''}';
      if (operation == 'upsert' && incomingPayload is Map) {
        payload = Map<String, dynamic>.from(incomingPayload);
      }
    } else if (collection == 'businessProfile') {
      final currentBusiness = draft['business'];
      operation = currentBusiness is Map ? 'upsert' : 'delete';
      if (currentBusiness is Map) {
        payload = {
          'id': 'business-profile',
          ...currentBusiness.cast<String, dynamic>(),
        };
      }
    } else {
      final current = (draft[collection] as List? ?? const [])
          .whereType<Map>()
          .where((record) => '${record['id']}' == entityId)
          .firstOrNull;
      operation = current == null ? 'delete' : 'upsert';
      if (current != null) payload = Map<String, dynamic>.from(current);
    }
    if (operation != 'delete' &&
        (payload == null || '${payload['id'] ?? ''}' != entityId)) {
      _notice('The selected sync version is incomplete and was not applied.');
      return;
    }
    if (collection == 'businessProfile') {
      if (operation == 'delete') {
        draft.remove('business');
      } else {
        draft['business'] = Map<String, dynamic>.from(payload!)..remove('id');
      }
    } else {
      final records = draft[collection] as List? ?? <dynamic>[];
      if (operation == 'delete') {
        records.removeWhere(
          (record) => record is Map && '${record['id']}' == entityId,
        );
      } else {
        final index = records.indexWhere(
          (record) => record is Map && '${record['id']}' == entityId,
        );
        if (index < 0) {
          records.add(payload);
        } else {
          records[index] = payload;
        }
        draft[collection] = records;
      }
    }
    final now = DateTime.now().toIso8601String();
    conflict['reviewedAt'] = now;
    conflict['reviewedBy'] = currentUser['username'] ?? 'Owner';
    conflict['resolution'] = useIncoming ? 'incoming' : 'current';
    draft.putIfAbsent('syncResolutions', () => <dynamic>[]);
    (draft['syncResolutions'] as List).add({
      'id': 'RES-$conflictId-${_id()}',
      'collection': collection,
      'entityId': entityId,
      'operation': operation,
      'payload': ?payload,
      'conflictId': conflictId,
      'choice': useIncoming ? 'incoming' : 'current',
      'resolvedAt': now,
      'resolvedBy': currentUser['username'] ?? 'Owner',
    });
    await _commit(
      draft,
      action: 'Sync conflict resolved',
      detail:
          '$collection · ${useIncoming ? 'incoming version chosen' : 'current version kept'}',
    );
  }

  Future<void> _recordManualJournal() async {
    if (!_can('settings')) {
      _notice('Your account cannot post manual journal entries.');
      return;
    }
    final accounts = chartOfAccounts(data).keys.toList()..sort();
    final reference = TextEditingController();
    var postingDate = DateTime.now();
    final lines = <Map<String, dynamic>>[
      {
        'account': accounts.first,
        'debit': TextEditingController(),
        'credit': TextEditingController(),
      },
      {
        'account': accounts.first,
        'debit': TextEditingController(),
        'credit': TextEditingController(),
      },
    ];
    String error = '';
    final result = await showDialog<ManualJournalResult>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('Manual journal entry'),
          content: SizedBox(
            width: 720,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: reference,
                    decoration: const InputDecoration(
                      labelText: 'Description / reference',
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final selected = await showDatePicker(
                        context: ctx,
                        initialDate: postingDate,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (selected != null) {
                        refresh(() => postingDate = selected);
                      }
                    },
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: Text(
                      'Date: ${_date(postingDate.toIso8601String())}',
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...lines.asMap().entries.map((entry) {
                    final index = entry.key;
                    final line = entry.value;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: DropdownButtonFormField<String>(
                              initialValue: line['account'] as String,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Account',
                              ),
                              items: accounts
                                  .map(
                                    (account) => DropdownMenuItem(
                                      value: account,
                                      child: Text(
                                        account,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (value) => refresh(() {
                                if (value != null) line['account'] = value;
                              }),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller:
                                  line['debit'] as TextEditingController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Debit',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller:
                                  line['credit'] as TextEditingController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Credit',
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Remove line',
                            onPressed: lines.length <= 2
                                ? null
                                : () => refresh(() {
                                    final removed = lines.removeAt(index);
                                    (removed['debit'] as TextEditingController)
                                        .dispose();
                                    (removed['credit'] as TextEditingController)
                                        .dispose();
                                  }),
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                        ],
                      ),
                    );
                  }),
                  TextButton.icon(
                    onPressed: () => refresh(() {
                      lines.add({
                        'account': accounts.first,
                        'debit': TextEditingController(),
                        'credit': TextEditingController(),
                      });
                    }),
                    icon: const Icon(Icons.add),
                    label: const Text('Add account line'),
                  ),
                  if (error.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        error,
                        style: const TextStyle(color: Color(0xFFB3261E)),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: () async {
                try {
                  final entries = lines
                      .map(
                        (line) => <String, dynamic>{
                          'account': line['account'],
                          'debit':
                              (line['debit'] as TextEditingController).text,
                          'credit':
                              (line['credit'] as TextEditingController).text,
                        },
                      )
                      .toList();
                  final chart = chartOfAccounts(data);
                  for (final entry in entries) {
                    if (!{
                      'Income',
                      'Expense',
                    }.contains(chart[entry['account']])) {
                      continue;
                    }
                    final debit = double.tryParse('${entry['debit']}') ?? 0;
                    final credit = double.tryParse('${entry['credit']}') ?? 0;
                    final amount = debit > 0 ? debit : credit;
                    if (amount <= 0 || !amount.isFinite) continue;
                    final selectedAllocations = await _chooseCostAllocations(
                      total: amount,
                      title: 'Allocate ${entry['account']}',
                    );
                    if (selectedAllocations == null) return;
                    entry['costAllocations'] = selectedAllocations;
                  }
                  final outcome = createManualJournal(
                    data,
                    reference: reference.text,
                    date: postingDate,
                    actor: '${currentUser['username'] ?? 'Owner'}',
                    id: _id(),
                    entries: entries,
                  );
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx, outcome);
                } on FormatException catch (e) {
                  refresh(() => error = e.message);
                }
              },
              icon: const Icon(Icons.check),
              label: const Text('Post journal'),
            ),
          ],
        ),
      ),
    );
    final postedReference = reference.text.trim();
    reference.dispose();
    for (final line in lines) {
      (line['debit'] as TextEditingController).dispose();
      (line['credit'] as TextEditingController).dispose();
    }
    if (result == null) return;
    try {
      await _commit(
        result.data,
        action: 'Manual journal posted',
        detail: '$postedReference · ${_money(result.total)}',
      );
      _notice('Balanced manual journal posted to the ledger.');
    } catch (e) {
      _notice('Journal could not be saved. No ledger changes were applied. $e');
    }
  }

  Future<void> _editEcommerceOperatorSupply([Map? existing]) async {
    final business = data['business'] as Map? ?? const {};
    final today = DateTime.now();
    final registrations = gstRegistrationsForBusiness(business);
    final gstins = registrations
        .map((registration) => '${registration['gstin'] ?? ''}')
        .where((value) => value.isNotEmpty)
        .toList();
    if (gstins.isEmpty && '${business['gstin'] ?? ''}'.isNotEmpty) {
      gstins.add('${business['gstin']}');
    }
    final values = await _fieldsDialog(
      existing == null ? 'Add Table 15 supply' : 'Edit Table 15 supply',
      [
        ('section', 'Supply class'),
        ('businessGstin', 'Business GSTIN'),
        ('supplierGstin', 'Supplier GSTIN'),
        ('recipientGstin', 'Recipient GSTIN'),
        ('supplyDate', 'Supply date (YYYY-MM-DD)'),
        ('documentNumber', 'Document number'),
        ('documentDate', 'Document date (YYYY-MM-DD)'),
        ('placeOfSupply', 'Place of supply state code'),
        ('description', 'Item description'),
        ('hsn', 'HSN/SAC'),
        ('unit', 'Unit'),
        ('quantity', 'Quantity'),
        ('taxRate', 'GST rate %'),
        ('taxableValue', 'Taxable value'),
        ('igst', 'IGST'),
        ('cgst', 'CGST'),
        ('sgst', 'SGST/UTGST'),
        ('cess', 'Cess'),
        ('documentValue', 'Document value'),
      ],
      initial: {
        'section': existing?['section'] ?? 'B2B',
        'businessGstin': existing?['businessGstin'] ?? business['gstin'] ?? '',
        'supplyDate':
            existing?['supplyDate'] ??
            '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}',
        'placeOfSupply': existing?['placeOfSupply'] ?? '',
        'quantity': existing?['quantity'] ?? '',
        'taxRate': existing?['taxRate'] ?? '',
        'taxableValue': existing?['taxableValue'] ?? '',
        'igst': existing?['igst'] ?? '',
        'cgst': existing?['cgst'] ?? '',
        'sgst': existing?['sgst'] ?? '',
        'cess': existing?['cess'] ?? '',
        'documentValue': existing?['documentValue'] ?? '',
        ...?existing,
      },
      selectOptions: {
        'section': ecommerceOperatorSupplySections.keys.toList(),
        if (gstins.isNotEmpty) 'businessGstin': gstins,
      },
    );
    if (values == null) return;
    try {
      final validated = validateEcommerceOperatorSupply({
        ...values,
        'id': existing?['id'] ?? _id(),
        'createdAt': existing?['createdAt'] ?? DateTime.now().toIso8601String(),
        if (values['documentValue']?.isEmpty ?? true) 'documentValue': null,
      });
      final draft = _draft();
      final entries = (draft['ecommerceOperatorSupplies'] as List).cast<Map>();
      final index = entries.indexWhere((row) => row['id'] == validated['id']);
      if (index < 0) {
        entries.insert(0, validated);
      } else {
        entries[index] = {
          ...validated,
          'updatedAt': DateTime.now().toIso8601String(),
        };
      }
      await _commit(
        draft,
        action: existing == null
            ? 'E-commerce Table 15 supply added'
            : 'E-commerce Table 15 supply edited',
        detail: '${validated['section']} · ${validated['description']}',
      );
    } catch (error) {
      _notice('Table 15 supply was not saved. $error');
    }
  }

  Future<void> _deleteEcommerceOperatorSupply(Map supply) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Table 15 supply?'),
        content: Text(
          'Delete ${supply['description']} from the review workpaper?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final draft = _draft();
    (draft['ecommerceOperatorSupplies'] as List).removeWhere(
      (row) => row is Map && row['id'] == supply['id'],
    );
    await _commit(
      draft,
      action: 'E-commerce Table 15 supply deleted',
      detail: '${supply['section']} · ${supply['description']}',
    );
  }

  Map<String, dynamic> _draft() =>
      (jsonDecode(jsonEncode(data)) as Map).cast<String, dynamic>();

  Future<void> _commit(
    Map<String, dynamic> draft, {
    required String action,
    required String detail,
  }) async {
    final timestamp = DateTime.now();
    final changes = summarizeAuditChanges(data, draft);
    (draft['audit'] as List).insert(0, {
      'action': action,
      'detail': detail,
      'changes': changes,
      'at': timestamp.toIso8601String(),
      'user': currentUser['username'] ?? 'Owner',
    });
    appendSyncChanges(
      before: data,
      after: draft,
      deviceId: '${data['syncDeviceId'] ?? _id()}',
      changedAt: timestamp,
    );
    final target = workspace;
    if (target == null) throw StateError('The workspace is locked.');
    await target.save(draft);
    if (!mounted || workspace != target || !ready) return;
    data = draft;
    if (mounted) setState(() {});
  }

  Future<void> _setup(
    Map<String, dynamic> profile,
    String mode,
    String portablePath,
    String portablePassword,
    String ownerPassword,
  ) async {
    final seedImportPath = profile.remove('_seedImportPath')?.toString();
    final seedImportType = profile.remove('_seedImportType')?.toString();
    final whatsappSettings = profile.remove('_whatsappSettings') as Map?;
    final ownerUsername =
        profile.remove('_ownerUsername')?.toString().trim() ?? '';
    if (profile['name']?.toString().trim().isEmpty ?? true) {
      throw const FormatException('Enter your business name.');
    }
    if (ownerUsername.length < 3) {
      throw const FormatException(
        'Choose an owner login name with at least 3 characters.',
      );
    }
    if (ownerPassword.length < 8) {
      throw const FormatException(
        'Choose an owner login password with at least 8 characters.',
      );
    }
    if (mode == 'Portable' && portablePassword.length < 8) {
      throw const FormatException(
        'Choose a portable data password with at least 8 characters.',
      );
    }
    final Directory target;
    if (mode == 'Portable') {
      target = Directory(portablePath.trim());
    } else {
      target = await getApplicationSupportDirectory();
    }
    if (mode == 'Portable' && portablePath.trim().isEmpty) {
      throw Exception('Choose a folder on your external drive.');
    }
    if (mode == 'Portable' &&
        !target.path.toLowerCase().contains(':\\') &&
        !target.path.startsWith('\\\\')) {
      throw Exception('Portable mode needs a drive or network path.');
    }
    if (mode == 'Portable') {
      await _requireExternalPortablePath(target.path);
    }
    if (await File('${target.path}${Platform.pathSeparator}business.enc')
        .exists()) {
      throw const FormatException(
        'An encrypted workspace already exists in this folder. Choose another folder or open the existing portable workspace.',
      );
    }
    await target.create(recursive: true);
    final saltBytes = mode == 'Portable' ? randomBytes(16) : null;
    final portableSalt = saltBytes == null ? null : base64Encode(saltBytes);
    final key = mode == 'Portable'
        ? derivePasswordKey(
            portablePassword,
            saltBytes!,
            iterations: passwordIterations,
          )
        : enc.Key.fromSecureRandom(32);
    workspace = EncryptedWorkspaceRepository(
      BusinessStore(
        target,
        key,
        salt: portableSalt,
        kdfIterations: passwordIterations,
      ),
    );
    if (mode == 'Portable') {
      portablePath = target.path;
      portableUnlock = false;
    }
    final ownerSalt = randomBytes(16);
    final ownerName = (profile['owner'] as String? ?? '').trim();
    data = {
      'business': profile,
      'users': <dynamic>[
        {
          'id': _id(),
          'username': ownerUsername,
          'usernameKey': usernameKey(ownerUsername),
          'displayName': ownerName,
          'role': 'Owner',
          'salt': base64Encode(ownerSalt),
          'passwordHash': hashUserPassword(ownerPassword, ownerSalt),
          'passwordIterations': passwordIterations,
          'createdAt': DateTime.now().toIso8601String(),
        },
      ],
      'products': <dynamic>[],
      'contacts': <dynamic>[],
      'sales': <dynamic>[],
      'purchases': <dynamic>[],
      'orders': <dynamic>[],
      'quotations': <dynamic>[],
      'proformas': <dynamic>[],
      'priceLists': <dynamic>[],
      'customerPrices': <dynamic>[],
      'customerPriceListAssignments': <dynamic>[],
      'collectionPromises': <dynamic>[],
      'expenses': <dynamic>[],
      'payments': <dynamic>[],
      'interestCharges': <dynamic>[],
      'interestLedgerCharges': <dynamic>[],
      'audit': <dynamic>[],
      'stockMovements': <dynamic>[],
      'journals': <dynamic>[],
      'returns': <dynamic>[],
      'settings': <String, dynamic>{
        if (whatsappSettings != null)
          'whatsapp': whatsappSettings.cast<String, dynamic>(),
      },
      'whatsappQueue': <dynamic>[],
      'syncEvents': <dynamic>[],
      'syncVersions': <String, dynamic>{},
      'syncTombstones': <String, dynamic>{},
      'syncConflicts': <dynamic>[],
      'syncResolutions': <dynamic>[],
      'syncPeers': <dynamic>[],
      'syncServerPort': 0,
      'syncServerSecret': '',
      'syncSequence': 0,
      'syncDeviceId': _id(),
      'gst2bRecords': <dynamic>[],
      'ewayBills': <dynamic>[],
      'irnResponses': <dynamic>[],
      'ecommerceOperatorSupplies': <dynamic>[],
      'bankStatementRows': <dynamic>[],
      'costCategories': <dynamic>[],
      'costCenters': <dynamic>[],
      'budgets': <dynamic>[],
      'scenarios': <dynamic>[],
      'scenarioVouchers': <dynamic>[],
      'bankStatementBatches': <dynamic>[],
    };
    await workspace!.save(data);
    if (mode == 'Installed') {
      await secureStorage.write(
        key: 'aangan.setup',
        value: jsonEncode({'mode': mode}),
      );
      await secureStorage.write(key: 'aangan.key', value: key.base64);
      await secureStorage.delete(key: 'aangan.loginAttempts');
    }
    businessName = profile['name'].toString();
    activeCurrency = profile['currency']?.toString() ?? 'INR';
    _loadedWorkspace();
    await _unlockWithUser(data['users'][0] as Map<String, dynamic>);
    if (seedImportPath != null &&
        seedImportPath.isNotEmpty &&
        seedImportType != null) {
      await _importSpreadsheet(seedImportPath, seedImportType);
    }
  }

  Future<void> _unlock(String password) async {
    final wait = _loginAttempts.remaining(DateTime.now());
    if (wait > Duration.zero) {
      throw FormatException(_loginWaitMessage(wait));
    }
    await _requireExternalPortablePath(portablePath);
    try {
      final candidate = EncryptedWorkspaceRepository(
        await BusinessStore.openPortable(Directory(portablePath), password),
      );
      final opened = _normalize(await candidate.load());
      final removedCloudAi = _removeLegacyCloudAiSettings(opened);
      if (removedCloudAi) await candidate.save(opened);
      workspace = candidate;
      data = opened;
      businessName =
          (data['business'] as Map?)?['name']?.toString() ?? 'Your business';
      activeCurrency =
          (data['business'] as Map?)?['currency']?.toString() ?? 'INR';
      _loadedWorkspace();
      _loginAttempts.reset();
      try {
        await _persistPortableLoginAttempts(clear: true);
      } catch (_) {
        // The valid password still opens the workspace if the removable drive
        // becomes read-only after it was opened.
      }
      setState(() => error = '');
    } on FormatException catch (failure) {
      if (failure.message != 'Workspace file not found.') {
        final wait = _loginAttempts.recordFailure(DateTime.now());
        try {
          await _persistPortableLoginAttempts(clear: false);
        } catch (_) {
          // Keep the current-session limiter active if the external drive is
          // temporarily unable to persist its backoff state.
        }
        if (wait > Duration.zero) {
          throw FormatException(_loginWaitMessage(wait));
        }
      }
      rethrow;
    }
  }

  Future<void> _openPortable(String path, String password) async {
    portablePath = path;
    await _requireExternalPortablePath(path);
    await _restorePortableLoginAttempts(path);
    await _unlock(password);
  }

  Future<void> _resetWorkspace() async {
    final setup = await secureStorage.read(key: 'aangan.setup');
    final config = setup == null
        ? <String, dynamic>{}
        : jsonDecode(setup) as Map<String, dynamic>;
    final activePortable =
        portableUnlock || workspace?.salt != null || portablePath.isNotEmpty;
    final installed = !activePortable && config['mode'] == 'Installed';
    final directory =
        workspace?.directory ??
        (activePortable
            ? Directory(portablePath)
            : await getApplicationSupportDirectory());
    if (directory.path.trim().isEmpty || !mounted) return;
    final confirmation = TextEditingController();
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) => AlertDialog(
          title: const Text('Delete this workspace?'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'This permanently deletes the encrypted workspace and its local recovery copies. You cannot recover it without a separate backup. Separate backups and exported files are not deleted.',
                ),
                const SizedBox(height: 16),
                Text('Workspace: ${directory.path}'),
                const SizedBox(height: 16),
                const Text('Type DELETE to confirm.'),
                const SizedBox(height: 8),
                TextField(
                  controller: confirmation,
                  autofocus: true,
                  onChanged: (_) => refresh(() {}),
                  decoration: const InputDecoration(labelText: 'Confirmation'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.red.shade700,
              ),
              onPressed: confirmation.text.trim() == 'DELETE'
                  ? () => Navigator.pop(dialogContext, true)
                  : null,
              child: const Text('Delete workspace'),
            ),
          ],
        ),
      ),
    );
    confirmation.dispose();
    if (approved != true || !mounted) return;
    setState(() => loading = true);
    try {
      _lockTimer?.cancel();
      _reminderTimer?.cancel();
      _syncTimer?.cancel();
      _whatsAppSchedulerAuthorized = false;
      await _stopSyncServer();
      await BusinessStore.deleteWorkspaceFiles(directory);
      if (activePortable) {
        try {
          await PortableLoginAttemptStore(directory).clear();
        } catch (_) {
          // The backoff file contains no business data and must not prevent a
          // confirmed workspace reset if the drive is read-only.
        }
      }
      if (installed) {
        await secureStorage.delete(key: 'aangan.key');
        await secureStorage.delete(key: 'aangan.setup');
        await secureStorage.delete(key: 'aangan.loginAttempts');
      }
      workspace = null;
      data = {};
      currentUser = {};
      businessName = 'Your business';
      activeCurrency = 'INR';
      workspaceOpen = false;
      needsFirstUser = false;
      ready = false;
      installedKeyUnavailable = false;
      portableUnlock = false;
      portablePath = '';
      _loginAttempts.reset();
      error = '';
    } catch (e) {
      error = 'Could not delete the workspace: $e';
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _openPortableFromRecovery() async {
    final path = await getDirectoryPath(
      confirmButtonText: 'Choose portable workspace',
    );
    if (path == null || !mounted) return;
    final password = TextEditingController();
    final entered = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Open portable workspace'),
        content: TextField(
          controller: password,
          obscureText: true,
          autofocus: true,
          onSubmitted: (value) => Navigator.pop(dialogContext, value),
          decoration: const InputDecoration(labelText: 'Workspace password'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, password.text),
            child: const Text('Unlock'),
          ),
        ],
      ),
    );
    password.dispose();
    if (entered == null || entered.isEmpty || !mounted) return;
    try {
      await _openPortable(path, entered);
      if (mounted) setState(() => installedKeyUnavailable = false);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not open that portable workspace.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final workspaceSnapshot = ref.watch(workspaceDataProvider);
    if (loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: green)),
      );
    }
    if (installedKeyUnavailable) {
      return InstalledKeyRecoveryPage(
        error: error,
        onOpenPortable: _openPortableFromRecovery,
      );
    }
    if (!workspaceOpen) {
      return portableUnlock
          ? UnlockPage(
              path: portablePath,
              onUnlock: _unlock,
              onReset: _resetWorkspace,
              error: error,
            )
          : SetupPage(
              error: error,
              onComplete: _setup,
              onOpenPortable: _openPortable,
            );
    }
    if (!ready && needsFirstUser) {
      return FirstUserPage(onCreate: _createFirstUser);
    }
    if (!ready) {
      return LoginPage(
        users: workspaceSnapshot['users'] as List? ?? const [],
        onLogin: _login,
        onReset: _resetWorkspace,
      );
    }
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): _searchWorkspace,
        const SingleActivator(LogicalKeyboardKey.keyL, control: true, shift: true): () { _discardUnlockedWorkspace(); },
      },
      child: Listener(
      onPointerDown: (_) => _resetLockTimer(),
      onPointerMove: (_) => _resetLockTimer(),
      onPointerSignal: (_) => _resetLockTimer(),
      child: Focus(
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent) _resetLockTimer();
          return KeyEventResult.ignored;
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < 850;
            return Scaffold(
              body: Row(
                children: [
                  if (!narrow) _sidebar(),
                  Expanded(
                    child: Column(
                      children: [
                        _topbar(narrow),
                        Expanded(child: _content()),
                      ],
                    ),
                  ),
                ],
              ),
              bottomNavigationBar: narrow
                  ? NavigationBar(
                      selectedIndex: switch (page) {
                        1 => 1,
                        3 => 2,
                        4 => 3,
                        2 || 5 || 6 || 7 || 8 || 9 => 4,
                        _ => 0,
                      },
                      onDestinationSelected: (i) {
                        if (i == 4) {
                          _showMorePages();
                          return;
                        }
                        final target = const [0, 1, 3, 4, 8][i];
                        if (_can(_pagePermission(target))) {
                          setState(() => page = target);
                        } else {
                          _notice(
                            'This account does not have access to that area.',
                          );
                        }
                      },
                      destinations: const [
                        NavigationDestination(
                          icon: Icon(Icons.space_dashboard_outlined),
                          label: 'Home',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.receipt_long_outlined),
                          label: 'Sales',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.inventory_2_outlined),
                          label: 'Stock',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.people_alt_outlined),
                          label: 'People',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.menu_rounded),
                          label: 'More',
                        ),
                      ],
                    )
                  : null,
            );
          },
        ),
      ),
    ));
  }

  Future<void> _showMorePages() async {
    final extra = [
      2,
      5,
      6,
      7,
      8,
      9,
      10,
    ].where((i) => _can(_pagePermission(i))).toList();
    if (extra.isEmpty) {
      _notice('No other pages are assigned to this role.');
      return;
    }
    final target = await showModalBottomSheet<int>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: extra
              .map(
                (i) => ListTile(
                  leading: Icon(sections[i].$2, color: green),
                  title: Text(sections[i].$1),
                  onTap: () => Navigator.pop(ctx, i),
                ),
              )
              .toList(),
        ),
      ),
    );
    if (target != null && mounted) setState(() => page = target);
  }

  Widget _sidebar() {
    final allowedPages = List.generate(
      sections.length,
      (i) => i,
    ).where((i) => _can(_pagePermission(i))).toList();
    return Container(
      width: 236,
      color: const Color(0xFFEEF2ED),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(22, 24, 18, 28),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: green,
                  child: Icon(Icons.spa_outlined, color: Colors.white),
                ),
                SizedBox(width: 11),
                Text(
                  'Aangan',
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              businessName,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: muted, fontSize: 13),
            ),
          ),
          const SizedBox(height: 22),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: allowedPages.length,
              itemBuilder: (context, visibleIndex) {
                final i = allowedPages[visibleIndex];
                final selected = i == page;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: ListTile(
                    selected: selected,
                    selectedTileColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    leading: Icon(
                      sections[i].$2,
                      color: selected ? green : muted,
                    ),
                    title: Text(
                      sections[i].$1,
                      style: TextStyle(
                        color: selected ? ink : muted,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                    onTap: () => setState(() => page = i),
                  ),
                );
              },
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(18),
            child: Row(
              children: [
                Icon(Icons.lock_outline, size: 16, color: green),
                SizedBox(width: 8),
                Text(
                  'Private, encrypted data',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _searchOpen = false;
  Future<void> _searchWorkspace() async {
    if (_searchOpen || !ready) return;
    _searchOpen = true;
    try {
      final result = await showSearch<WorkspaceSearchResult?>(
        context: context,
        delegate: WorkspaceSearchDelegate(search: (query) {
          if (!ready || !workspaceOpen) return const [];
          return searchWorkspace(data, {
            for (final permission in ['products','contacts','sales','purchases','reports'])
              if (_can(permission)) permission,
          }, query);
        }),
      );
      if (result == null || !mounted || !ready || !workspaceOpen || !_can(result.collection)) return;
      final record = (data[result.collection] as List? ?? const []).whereType<Map>()
          .where((row) => '${row['id']}' == result.id).firstOrNull;
      if (record == null) return;
      switch (result.collection) {
        case 'products': await _showStockHistory(record);
        case 'contacts': await _showContactProfile(record);
        case 'sales': if (_can('reports')) _showRecord(record, 'Sale');
        case 'purchases': if (_can('reports')) _showRecord(record, 'Purchase');
      }
    } finally {
      _searchOpen = false;
    }
  }

  Widget _topbar(bool narrow) => Container(
    height: 76,
    padding: const EdgeInsets.symmetric(horizontal: 28),
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(bottom: BorderSide(color: line)),
    ),
    child: Row(
      children: [
        if (narrow)
          const Padding(
            padding: EdgeInsets.only(right: 10),
            child: Icon(Icons.spa_outlined, color: green),
          ),
        Text(
          sections[page].$1,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: ink,
          ),
        ),
        const Spacer(),
        IconButton(
          tooltip: 'Search workspace (Ctrl+K)',
          onPressed: _searchWorkspace,
          icon: const Icon(Icons.search),
        ),
        IconButton(
          tooltip: 'Lock workspace',
          onPressed: _discardUnlockedWorkspace,
          icon: const Icon(Icons.lock_outline, color: green, size: 18),
        ),
        const SizedBox(width: 8),
        Text(
          '${currentUser['displayName'] ?? currentUser['username']} · ${currentUser['role']}',
          style: const TextStyle(color: muted),
        ),
        const SizedBox(width: 16),
        WorkspaceActions(
          permissions: {
            for (final permission in ['sales','purchases','payments','expenses','editProducts','editContacts'])
              if (_can(permission)) permission,
          },
          onSelected: (action) {
            if (action == 'payment') {
              _addPayment();
            } else if (action == 'expense') {
              _addExpense();
            } else {
              _quickAdd(action);
            }
          },
        ),
      ],
    ),
  );

  Widget _content() {
    final workspaceSnapshot = ref.watch(workspaceDataProvider);
    final products = ref.watch(productRepositoryProvider);
    final contacts = ref.watch(contactRepositoryProvider);
    final sales = ref.watch(salesRepositoryProvider);
    final purchases = ref.watch(purchaseRepositoryProvider);
    if (!_can(_pagePermission(page))) {
      return const Center(
        child: Text('Your account does not have access to this area.'),
      );
    }
    return switch (page) {
      0 => Dashboard(
        data: workspaceSnapshot,
        onNavigate: (i) => setState(() => page = i),
        onQuick: _quickAdd,
        onReorder: _sendReorderMessage,
        canCreateSale: _can('sales'),
        canCreatePurchase: _can('purchases'),
        canAddProduct: _can('editProducts'),
        canAddContact: _can('editContacts'),
        canViewReports: _can('reports'),
        onAi: _can('reports')
            ? () => _askAI(
                initialQuestion: 'Summarize my business this month and suggest the next actions I should consider.',
              )
            : null,
      ),
      1 => RecordsPage(
        title: 'Sales',
        kind: 'sales',
        records: sales.history(),
        onAdd: () => _recordDocument('Sales'),
        onReturn: () => _recordReturn('sale'),
        onOpen: (r) => _showRecord(r, 'Sale'),
        onOpenReturn: (r) => _openReturnedDocument(r),
      ),
      2 => RecordsPage(
        title: 'Purchases',
        kind: 'purchases',
        records: purchases.history(),
        onAdd: () => _recordDocument('Purchases'),
        onReturn: () => _recordReturn('purchase'),
        onOpen: (r) => _showRecord(r, 'Purchase'),
        onOpenReturn: (r) => _openReturnedDocument(r),
      ),
      3 => ProductsPage(
        products: products.all(),
        onAdd: () => _addProduct(),
        onEdit: _editProduct,
        onDelete: _deleteProduct,
        onStockHistory: _showStockHistory,
        canEdit: _can('editProducts'),
        canDelete: _can('delete'),
      ),
      4 => PeoplePage(
        contacts: contacts.all(),
        nextActions: crmNextActions(data, now: DateTime.now()),
        onAdd: () => _addContact(),
        onAddProspect: _addProspect,
        onOpen: _showContactProfile,
        onDelete: _deleteContact,
        canEdit: _can('editContacts'),
        showBalances: _can('reports'),
        canDelete: _can('delete'),
      ),
      5 => PaymentsPage(
        data: workspaceSnapshot,
        onAdd: () => _addPayment(),
        onAllocate: _allocatePaymentAdvance,
        onReturnCredit: _manageReturnCredit,
        canAllocate: _can('payments'),
        canPrintCheques: _can('payments'),
        onPrintCheque: _printChequePayment,
      ),
      6 => ExpensesPage(data: workspaceSnapshot, onAdd: () => _addExpense()),
      7 => ReportsPage(
        data: workspaceSnapshot,
        canPostJournal: _can('settings'),
        canPostInterest: _can('settings'),
        onAddLedgerInterestRule: () => _editLedgerInterestRule(),
        onEditLedgerInterestRule: _editLedgerInterestRule,
        onPostLedgerInterest: _recordLedgerInterestCharge,
        canExport: _can('export'),
        canImport: _can('import'),
        onAddJournal: _recordManualJournal,
        onPostInterest: _recordInterestCharge,
        onExport: _exportReport,
        onImportGstr2b: () =>
            _importCsv(initialType: 'GSTR-2B purchase matching'),
        canManageEcoSupplies: _can('settings'),
        onAddEcoSupply: () => _editEcommerceOperatorSupply(),
        onEditEcoSupply: _editEcommerceOperatorSupply,
        onDeleteEcoSupply: _deleteEcommerceOperatorSupply,
      ),
      9 => OrdersPage(
        orders: (workspaceSnapshot['orders'] as List? ?? const [])
            .whereType<Map>()
            .where(
              (order) => _can(order['kind'] == 'sale' ? 'sales' : 'purchases'),
            )
            .map((order) => Map<String, dynamic>.from(order))
            .toList(),
        canCreateSale: _can('sales'),
        canCreatePurchase: _can('purchases'),
        onCreateSale: () => _createBusinessOrder('sale'),
        onCreatePurchase: () => _createBusinessOrder('purchase'),
        onFulfill: _fulfillBusinessOrder,
        onCancel: _cancelBusinessOrder,
        onOpen: _showBusinessOrder,
      ),
      10 => QuotationPage(
        quotations: (workspaceSnapshot['quotations'] as List? ?? const [])
            .whereType<Map>()
            .map((quote) => Map<String, dynamic>.from(quote))
            .toList(),
        canManage: _can('sales'),
        canExport: _can('export'),
        onCreate: () => _editQuotation(),
        onEdit: (quote) => _editQuotation(quote),
        onStatus: _setQuotationStatus,
        onExport: _exportQuotationPdf,
        onPrint: _printQuotationPdf,
        onShareWhatsApp: _shareQuotationWhatsApp,
        onConvert: _convertQuotationToOrder,
      ),
      11 => ProformaPage(
        proformas: (workspaceSnapshot['proformas'] as List? ?? const [])
            .whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row))
            .toList(),
        canManage: _can('sales'),
        canExport: _can('export'),
        onCreate: () => _editProforma(),
        onEdit: _editProforma,
        onExport: _exportProformaPdf,
      ),
      12 => PricingPage(
        data: workspaceSnapshot,
        currency: baseCurrencyCode(workspaceSnapshot),
        canManage: _can('settings'),
        onSaveList: _savePriceList,
        onAssignList: _assignCustomerPriceList,
        onSaveCustomerPrice: _saveCustomerPrice,
      ),
      13 => CollectionsPage(
        data: workspaceSnapshot,
        canRecordPromise: _can('reports') && _can('payments'),
        onRecordPromise: _recordCollectionPromise,
      ),
      _ => SettingsPage(
        data: workspaceSnapshot,
        storageMode: workspace?.salt != null ? 'Portable' : 'Installed',
        storageLocation: workspace?.directory.path ?? 'Unavailable',
        syncSharingActive: _syncServer != null,
        automaticBackupError: workspace?.automaticBackupError,
        onEditBusiness: _editBusinessProfile,
        onBusinessLogo: _chooseBusinessLogo,
        onExchangeRates: _manageExchangeRates,
        onRevalueForeignBalances: _revalueForeignBalances,
        onPrinterSetup: _configurePrinter,
        onChequeLayout: _configureChequeLayout,
        onWhatsApp: _configureWhatsApp,
        onMessages: _showWhatsAppHistory,
        onLocalAiInfo: _showLocalAiInfo,
        onBackup: _backup,
        onAutomaticBackup: _configureAutomaticBackup,
        onAutoLock: _configureAutoLock,
        onRestore: _restoreBackup,
        onImport: _importCsv,
        onReplayTallyHistory: _replayTallyInvoiceHistory,
        onReplayTallySettlements: _replayTallySettlementHistory,
        onReplayTallyReturns: _replayTallyReturnsHistory,
        onReplayTallyStock: _replayTallyStockHistory,
        onReplayTallyStockJournals: _replayTallyStockJournalHistory,
        onExport: _exportReport,
        onAudit: _showAudit,
        onUsers: _manageUsers,
        onRolePermissions: _manageRolePermissions,
        canManageUsers: _can('users'),
        onChartOfAccounts: _manageChartOfAccounts,
        onCostCentres: _manageCostCentres,
        onBudgets: _manageBudgets,
        onScenarios: _manageScenarios,
        onBankReconciliation: _manageBankReconciliation,
        canManageAccounts: _can('settings'),
        canManageExchangeRates: _can('settings'),
        onGstRegistrations: _manageGstRegistrations,
        canManageGstRegistrations: _can('settings'),
        onLocalSync: _manageLocalSync,
        canManageSync: _can('settings'),
        canReplayTallyHistory: _can('settings') && _can('import'),
        onSyncConflicts: _showSyncConflicts,
      ),
    };
  }

  Future<void> _quickAdd(String type) async {
    if (type == 'sale') return _recordDocument('Sales');
    if (type == 'quotation') return _editQuotation();
    if (type == 'product') return _addProduct();
    if (type == 'contact') return _addContact();
    return _recordDocument('Purchases');
  }

  Future<void> _editQuotation([Map<String, dynamic>? existing]) async {
    if (!ready || workspace == null || !_can('sales')) {
      _notice('Your account cannot manage quotations.');
      return;
    }
    final customers = (data['contacts'] as List? ?? const [])
        .whereType<Map>()
        .where((row) => row['type'] == 'Customer');
    final products = (data['products'] as List? ?? const []).whereType<Map>();
    if (customers.isEmpty || products.isEmpty) {
      _notice('Add a customer and product before creating a quotation.');
      return;
    }
    final input = await showDialog<QuotationInput>(
      context: context,
      builder: (_) => QuotationEditor(
        data: _draft(),
        actor: '${currentUser['username'] ?? 'Owner'}',
        initial: existing,
      ),
    );
    if (input == null ||
        !mounted ||
        !ready ||
        workspace == null ||
        !_can('sales') ||
        _quotationBusy) {
      return;
    }
    _quotationBusy = true;
    try {
      final updated = existing == null
          ? createQuotation(data, input, id: _id()).data
          : reviseQuotation(data, id: '${existing['id']}', input: input);
      await _persistTransactionSnapshot(updated);
      _notice(existing == null ? 'Quotation saved as a draft.' : 'Quotation draft updated.');
    } on FormatException catch (caught) {
      _notice(caught.message);
    } catch (caught) {
      _notice('Could not save the quotation. Existing records were kept. $caught');
    } finally {
      _quotationBusy = false;
    }
  }

  Future<void> _editProforma([Map<String, dynamic>? existing]) async {
    if (!ready || workspace == null || !_can('sales')) {
      _notice('Your account cannot manage proforma invoices.');
      return;
    }
    final input = await showDialog<QuotationInput>(
      context: context,
      builder: (_) => QuotationEditor(
        data: _draft(),
        actor: '${currentUser['username'] ?? 'Owner'}',
        initial: existing,
        documentLabel: 'proforma invoice',
      ),
    );
    if (input == null || !mounted || !ready || workspace == null ||
        !_can('sales') || _proformaBusy) {
      return;
    }
    _proformaBusy = true;
    try {
      final updated = existing == null
          ? createProforma(data, input, id: _id()).data
          : reviseProforma(data, id: '${existing['id']}', input: input);
      await _persistTransactionSnapshot(updated);
      _notice(existing == null ? 'Proforma draft saved.' : 'Proforma draft updated.');
    } on FormatException catch (caught) {
      _notice(caught.message);
    } catch (caught) {
      _notice('Could not save the proforma. Existing records were kept. $caught');
    } finally {
      _proformaBusy = false;
    }
  }

  Future<void> _savePriceList(String? existingId, String name, String from,
      String? until, String productId, double price) async {
    if (!ready || workspace == null || !_can('settings') || _pricingBusy) return;
    _pricingBusy = true;
    try {
      final existing = (data['priceLists'] as List? ?? const [])
          .whereType<Map>()
          .where((row) => row['id'] == existingId)
          .firstOrNull;
      final prices = <String, num>{
        for (final entry in (existing?['prices'] as Map? ?? const {}).entries)
          if (entry.value is num) '${entry.key}': entry.value as num,
        productId: price,
      };
      final updated = upsertPriceList(data,
        id: existingId ?? _id(), name: name, validFrom: from,
        validUntil: until, prices: prices,
        actor: '${currentUser['username'] ?? 'Owner'}', at: DateTime.now());
      await _persistTransactionSnapshot(updated);
      _notice('Price list saved.');
    } on FormatException catch (caught) {
      _notice(caught.message);
    } catch (caught) {
      _notice('Could not save the price list. $caught');
    } finally {
      _pricingBusy = false;
    }
  }

  Future<void> _assignCustomerPriceList(String customerId, String? listId) async {
    if (!ready || workspace == null || !_can('settings') || _pricingBusy) return;
    _pricingBusy = true;
    try {
      final updated = assignCustomerPriceList(data, customerId: customerId,
        listId: listId, actor: '${currentUser['username'] ?? 'Owner'}',
        at: DateTime.now());
      await _persistTransactionSnapshot(updated);
      _notice('Customer price list assignment saved.');
    } on FormatException catch (caught) {
      _notice(caught.message);
    } catch (caught) {
      _notice('Could not assign the price list. $caught');
    } finally {
      _pricingBusy = false;
    }
  }

  Future<void> _saveCustomerPrice(String? existingId, String customerId,
      String productId, double price, String from, String? until) async {
    if (!ready || workspace == null || !_can('settings') || _pricingBusy) return;
    _pricingBusy = true;
    try {
      final updated = upsertCustomerPrice(data, id: existingId ?? _id(),
        customerId: customerId, productId: productId, price: price,
        validFrom: from, validUntil: until,
        actor: '${currentUser['username'] ?? 'Owner'}', at: DateTime.now());
      await _persistTransactionSnapshot(updated);
      _notice('Customer price saved.');
    } on FormatException catch (caught) {
      _notice(caught.message);
    } catch (caught) {
      _notice('Could not save the customer price. $caught');
    } finally {
      _pricingBusy = false;
    }
  }

  Future<void> _recordCollectionPromise(CollectionInvoiceRow row) async {
    if (!_can('reports') || !_can('payments') || _collectionBusy) return;
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final defaultDate = '${tomorrow.year}-${tomorrow.month.toString().padLeft(2, '0')}-${tomorrow.day.toString().padLeft(2, '0')}';
    final values = await _fieldsDialog('Record payment promise', [
      ('amount', 'Promised amount (₹)'),
      ('dueDate', 'Promised date (YYYY-MM-DD)'),
      ('note', 'Note'),
    ], initial: {
      'amount': '${row.outstanding ?? 0}',
      'dueDate': defaultDate,
    });
    if (values == null || !ready || workspace == null || _collectionBusy) return;
    _collectionBusy = true;
    try {
      final updated = recordPaymentPromise(data,
        id: _id(), invoiceId: row.invoiceId,
        amount: double.tryParse(values['amount'] ?? '') ?? double.nan,
        dueDate: values['dueDate'] ?? '', note: values['note'] ?? '',
        actor: '${currentUser['username'] ?? 'Owner'}', at: DateTime.now());
      await _persistTransactionSnapshot(updated);
      _notice('Payment promise recorded. No payment was posted.');
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (error) {
      _notice('Could not save the promise. Existing records were kept. $error');
    } finally {
      _collectionBusy = false;
    }
  }

  Future<void> _setQuotationStatus(
    Map<String, dynamic> quote,
    String status,
  ) async {
    if (!ready || workspace == null || !_can('sales') || _quotationBusy) return;
    _quotationBusy = true;
    try {
      final updated = changeQuotationStatus(
        data,
        id: '${quote['id']}',
        status: status,
        at: DateTime.now(),
        actor: '${currentUser['username'] ?? 'Owner'}',
      );
      await _persistTransactionSnapshot(updated);
      _notice('Quotation marked ${status.toLowerCase()}.');
    } on FormatException catch (caught) {
      _notice(caught.message);
    } catch (caught) {
      _notice('Could not update the quotation. Existing records were kept. $caught');
    } finally {
      _quotationBusy = false;
    }
  }

  Future<void> _convertQuotationToOrder(Map<String, dynamic> quote) async {
    if (!ready || workspace == null || !_can('sales') || _quotationBusy) return;
    _quotationBusy = true;
    try {
      final result = convertAcceptedQuotation(
        data,
        quotationId: '${quote['id']}',
        orderId: _id(),
        at: DateTime.now(),
        actor: '${currentUser['username'] ?? 'Owner'}',
      );
      if (!identical(result.data, data)) {
        await _persistTransactionSnapshot(result.data);
      }
      _notice('Quotation linked to sales order ${result.number}.');
    } on FormatException catch (caught) {
      _notice(caught.message);
    } catch (caught) {
      _notice('Could not convert the quotation. Existing records were kept. $caught');
    } finally {
      _quotationBusy = false;
    }
  }

  Future<void> _createBusinessOrder(String kind) async {
    final permission = kind == 'sale' ? 'sales' : 'purchases';
    if (!_can(permission)) {
      _notice('Your account cannot create this order.');
      return;
    }
    final contacts = (data['contacts'] as List? ?? const [])
        .where(
          (person) =>
              person['type'] == (kind == 'sale' ? 'Customer' : 'Supplier'),
        )
        .toList();
    final products = (data['products'] as List? ?? const []).cast<Map>();
    if (contacts.isEmpty || products.isEmpty) {
      _notice(
        'Add at least one product and ${kind == 'sale' ? 'customer' : 'supplier'} first.',
      );
      return;
    }
    final registrations = gstRegistrationsForBusiness(data['business'] as Map);
    var contactId = '${contacts.first['id']}';
    var productId = '${products.first['id']}';
    var businessGstin = registrations.firstOrNull?['gstin']?.toString() ?? '';
    var priceSource = kind == 'sale' ? 'Product default' : 'Supplier cost';
    double selectedOrderPrice() {
      if (kind == 'sale') {
        final selected = resolveSalePrice(data, customerId: contactId,
          productId: productId, at: DateTime.now());
        priceSource = selected.source;
        return selected.price;
      }
      priceSource = 'Supplier cost';
      return _number(products.firstWhere((row) => row['id'] == productId)['cost']);
    }
    var expectedDate = DateTime.now().add(const Duration(days: 7));
    final quantity = TextEditingController(text: '1');
    final price = TextEditingController(
      text: '${selectedOrderPrice()}',
    );
    final discount = TextEditingController(text: '0');
    final note = TextEditingController();
    final lines = <TransactionLineInput>[];
    Map<String, dynamic>? result;
    try {
      result = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, refresh) {
            TransactionPreview? preview;
            String? previewError;
            try {
              preview = calculateTransactionPreview(
                data: data,
                kind: kind,
                contactId: contactId,
                businessGstin: businessGstin,
                lines: lines,
                enforceAvailableStock: false,
              );
            } on FormatException catch (error) {
              previewError = error.message;
            }
            return AlertDialog(
              title: Text(
                kind == 'sale' ? 'Create sales order' : 'Create purchase order',
              ),
              content: SizedBox(
                width: 590,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: contactId,
                        decoration: InputDecoration(
                          labelText: kind == 'sale' ? 'Customer' : 'Supplier',
                        ),
                        items: contacts
                            .map(
                              (person) => DropdownMenuItem<String>(
                                value: '${person['id']}',
                                child: Text('${person['name']}'),
                              ),
                            )
                            .toList(),
                        onChanged: (value) => refresh(() {
                          contactId = value ?? contactId;
                          price.text = '${selectedOrderPrice()}';
                        }),
                      ),
                      if (registrations.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        DropdownButtonFormField<String>(
                          initialValue: businessGstin,
                          decoration: const InputDecoration(
                            labelText: 'Business GST registration',
                          ),
                          items: registrations
                              .map(
                                (registration) => DropdownMenuItem<String>(
                                  value: '${registration['gstin']}',
                                  child: Text(
                                    '${registration['name']} · ${registration['gstin']}',
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (value) => refresh(
                            () => businessGstin = value ?? businessGstin,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: productId,
                        decoration: const InputDecoration(labelText: 'Product'),
                        items: products
                            .map(
                              (product) => DropdownMenuItem<String>(
                                value: '${product['id']}',
                                child: Text(
                                  '${product['name']} · ${product['unit']}',
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (value) {
                          if (value == null) return;
                          refresh(() {
                            productId = value;
                            price.text = '${selectedOrderPrice()}';
                          });
                        },
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: quantity,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Quantity',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: price,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: InputDecoration(
                                labelText: kind == 'sale'
                                    ? 'Unit selling price'
                                    : 'Unit cost',
                              ),
                              onChanged: (_) => refresh(() => priceSource = 'Manual override'),
                            ),
                          ),
                        ],
                      ),
                      Text('Price source: $priceSource'),
                      const SizedBox(height: 10),
                      TextField(
                        controller: discount,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Line discount',
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () {
                            final qty = double.tryParse(quantity.text.trim());
                            final rate = double.tryParse(price.text.trim());
                            final cut = double.tryParse(discount.text.trim());
                            if (qty == null ||
                                rate == null ||
                                cut == null ||
                                !qty.isFinite ||
                                !rate.isFinite ||
                                !cut.isFinite ||
                                qty <= 0 ||
                                rate < 0 ||
                                cut < 0 ||
                                cut > qty * rate) {
                              _notice(
                                'Check the product quantity, price, and discount.',
                              );
                              return;
                            }
                            refresh(() {
                              lines.add(
                                TransactionLineInput(
                                  productId: productId,
                                  quantity: qty,
                                  unitPrice: rate,
                                  discount: cut,
                                  priceSource: priceSource,
                                ),
                              );
                              quantity.text = '1';
                              discount.text = '0';
                              price.text = '${selectedOrderPrice()}';
                            });
                          },
                          icon: const Icon(Icons.add),
                          label: Text(
                            'Add product${lines.isEmpty ? '' : ' (${lines.length})'}',
                          ),
                        ),
                      ),
                      if (lines.isNotEmpty)
                        ...lines.asMap().entries.map((entry) {
                          final line = entry.value;
                          final product = products.firstWhere(
                            (item) => item['id'] == line.productId,
                          );
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              '${product['name']} · ${line.quantity} ${product['unit']}',
                            ),
                            subtitle: Text(
                              '${_money(line.quantity * line.unitPrice - line.discount)} before tax · ${line.priceSource ?? 'Price not tagged'}',
                            ),
                            trailing: IconButton(
                              tooltip: 'Remove line',
                              onPressed: () =>
                                  refresh(() => lines.removeAt(entry.key)),
                              icon: const Icon(Icons.close),
                            ),
                          );
                        }),
                      if (lines.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          preview == null
                              ? (previewError ?? 'Review order values.')
                              : 'Estimated order total: ${_money(preview.total)}',
                        ),
                      ],
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final selected = await showDatePicker(
                            context: dialogContext,
                            initialDate: expectedDate,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                          );
                          if (selected != null) {
                            refresh(() => expectedDate = selected);
                          }
                        },
                        icon: const Icon(Icons.event_outlined),
                        label: Text(
                          'Expected ${kind == 'sale' ? 'delivery' : 'receipt'}: ${_date(expectedDate.toIso8601String())}',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: note,
                        decoration: const InputDecoration(
                          labelText: 'Order note (optional)',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    if (lines.isEmpty) {
                      _notice('Add at least one product to the order.');
                      return;
                    }
                    try {
                      calculateTransactionPreview(
                        data: data,
                        kind: kind,
                        contactId: contactId,
                        businessGstin: businessGstin,
                        lines: lines,
                        enforceAvailableStock: false,
                      );
                    } on FormatException catch (error) {
                      _notice(error.message);
                      return;
                    }
                    Navigator.pop(dialogContext, {
                      'contactId': contactId,
                      'businessGstin': businessGstin,
                      'expectedDate': expectedDate,
                      'lines': List<TransactionLineInput>.from(lines),
                      'note': note.text.trim(),
                    });
                  },
                  child: const Text('Save order'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      quantity.dispose();
      price.dispose();
      discount.dispose();
      note.dispose();
    }
    if (result == null || !mounted) return;
    try {
      final outcome = createOrder(
        data,
        OrderInput(
          kind: kind,
          contactId: result['contactId'] as String,
          businessGstin: result['businessGstin'] as String,
          expectedDate: result['expectedDate'] as DateTime,
          createdAt: DateTime.now(),
          actor: '${currentUser['username'] ?? 'Owner'}',
          lines: (result['lines'] as List).cast<TransactionLineInput>(),
          note: '${result['note'] ?? ''}',
        ),
        id: _id(),
      );
      await _persistTransactionSnapshot(outcome.data);
      _notice(
        '${outcome.number} saved for ${_money(outcome.amount)}. No stock or balance was changed.',
      );
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (error) {
      _notice('Could not save the order. $error');
    }
  }

  Future<void> _fulfillBusinessOrder(Map order) async {
    final kind = '${order['kind'] ?? ''}';
    if (!_can(kind == 'sale' ? 'sales' : 'purchases')) {
      _notice('Your account cannot fulfill this order.');
      return;
    }
    final items = (order['items'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final controllers = <String, TextEditingController>{};
    for (final line in items) {
      final remaining =
          _number(line['quantity']) - _number(line['fulfilledQuantity']);
      if (remaining > 0) {
        controllers['${line['id']}'] = TextEditingController(
          text: '$remaining',
        );
      }
    }
    final paid = TextEditingController(text: '0');
    var paymentMode = 'Cash';
    var dueDate = DateTime.now().add(const Duration(days: 30));
    Map<String, dynamic>? result;
    try {
      result = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, refresh) {
            final requested = <String, double>{};
            final transactionLines = <TransactionLineInput>[];
            String? previewError;
            for (final line in items) {
              final id = '${line['id']}';
              final input = controllers[id];
              if (input == null) continue;
              if (input.text.trim().isEmpty) continue;
              final qty = double.tryParse(input.text.trim());
              if (qty == null || !qty.isFinite || qty < 0) {
                previewError = 'Enter a valid non-negative quantity.';
                break;
              }
              if (qty == 0) continue;
              final ordered = _number(line['quantity']);
              final alreadyFulfilled = _number(line['fulfilledQuantity']);
              final remaining = ordered - alreadyFulfilled;
              if (qty > remaining + 1e-8) {
                previewError =
                    'Fulfill at most $remaining ${line['unit']} of ${line['product']}.';
                break;
              }
              final cumulative = alreadyFulfilled + qty;
              final totalDiscount = _number(line['discount']);
              final cumulativeDiscount = cumulative + 1e-8 >= ordered
                  ? totalDiscount
                  : (totalDiscount * cumulative / ordered * 100)
                            .roundToDouble() /
                        100;
              final fulfillmentDiscount =
                  (cumulativeDiscount - _number(line['fulfilledDiscount']))
                      .clamp(0, totalDiscount)
                      .toDouble();
              requested[id] = qty;
              transactionLines.add(
                TransactionLineInput(
                  productId: '${line['productId']}',
                  quantity: qty,
                  unitPrice: _number(line['unitPrice']),
                  discount: fulfillmentDiscount,
                ),
              );
            }
            TransactionPreview? preview;
            if (previewError == null && transactionLines.isNotEmpty) {
              try {
                preview = calculateTransactionPreview(
                  data: data,
                  kind: kind,
                  contactId: '${order['contactId']}',
                  businessGstin: '${order['businessGstin'] ?? ''}',
                  lines: transactionLines,
                );
              } on FormatException catch (error) {
                previewError = error.message;
              }
            }
            final paidAmount = double.tryParse(paid.text.trim());
            return AlertDialog(
              title: Text('Fulfill ${order['number']}'),
              content: SizedBox(
                width: 570,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '${kind == 'sale' ? 'Customer' : 'Supplier'}: ${order['contact']}',
                      ),
                      for (final line in items)
                        if (controllers.containsKey('${line['id']}'))
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${line['product']} · ${_number(line['quantity']) - _number(line['fulfilledQuantity'])} ${line['unit']} remaining',
                                  ),
                                ),
                                const SizedBox(width: 10),
                                SizedBox(
                                  width: 120,
                                  child: TextField(
                                    controller: controllers['${line['id']}'],
                                    onChanged: (_) => refresh(() {}),
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: const InputDecoration(
                                      labelText: 'Fulfill qty',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      const SizedBox(height: 12),
                      if (previewError != null)
                        Text(
                          previewError,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        )
                      else if (preview != null)
                        Text('Invoice total: ${_money(preview.total)}'),
                      const SizedBox(height: 10),
                      TextField(
                        controller: paid,
                        onChanged: (_) => refresh(() {}),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Paid now',
                          helperText:
                              'Leave 0 to record the remaining amount as due',
                        ),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: paymentMode,
                        decoration: const InputDecoration(
                          labelText: 'Payment mode',
                        ),
                        items: const ['Cash', 'Bank', 'UPI', 'Credit']
                            .map(
                              (mode) => DropdownMenuItem(
                                value: mode,
                                child: Text(mode),
                              ),
                            )
                            .toList(),
                        onChanged: (value) =>
                            refresh(() => paymentMode = value ?? 'Cash'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final selected = await showDatePicker(
                            context: dialogContext,
                            initialDate: dueDate,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                          );
                          if (selected != null) {
                            refresh(() => dueDate = selected);
                          }
                        },
                        icon: const Icon(Icons.event_outlined),
                        label: Text(
                          'Invoice due date: ${_date(dueDate.toIso8601String())}',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    if (requested.isEmpty ||
                        preview == null ||
                        previewError != null) {
                      _notice(
                        previewError ?? 'Enter a valid fulfillment quantity.',
                      );
                      return;
                    }
                    if (paidAmount == null ||
                        !paidAmount.isFinite ||
                        paidAmount < 0 ||
                        paidAmount > preview.total) {
                      _notice('Enter a valid amount up to the invoice total.');
                      return;
                    }
                    if (paidAmount > 0 && paymentMode == 'Credit') {
                      _notice(
                        'Choose Cash, Bank, or UPI when recording payment.',
                      );
                      return;
                    }
                    Navigator.pop(dialogContext, {
                      'quantities': requested,
                      'paid': paidAmount,
                      'paymentMode': paymentMode,
                      'dueDate': dueDate,
                    });
                  },
                  child: const Text('Create invoice'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      for (final controller in controllers.values) {
        controller.dispose();
      }
      paid.dispose();
    }
    if (result == null || !mounted) return;
    try {
      var costAllocations = <Map<String, dynamic>>[];
      if (kind == 'sale') {
        final fulfilled = (result['quantities'] as Map).map(
          (key, value) => MapEntry('$key', (value as num).toDouble()),
        );
        var subtotal = 0.0;
        for (final line in items) {
          final quantity = fulfilled['${line['id']}'] ?? 0.0;
          if (quantity <= 0) continue;
          final ordered = _number(line['quantity']);
          final alreadyFulfilled = _number(line['fulfilledQuantity']);
          final cumulative = alreadyFulfilled + quantity;
          final totalDiscount = _number(line['discount']);
          final cumulativeDiscount = cumulative + 1e-8 >= ordered
              ? totalDiscount
              : (totalDiscount * cumulative / ordered * 100).roundToDouble() /
                    100;
          final discountForThis =
              (cumulativeDiscount - _number(line['fulfilledDiscount']))
                  .clamp(0, totalDiscount)
                  .toDouble();
          subtotal += quantity * _number(line['unitPrice']) - discountForThis;
        }
        final selectedAllocations = await _chooseCostAllocations(
          total: subtotal,
          title: 'Allocate sales order income',
        );
        if (selectedAllocations == null || !mounted) return;
        costAllocations = selectedAllocations;
      }
      final outcome = fulfillOrder(
        source: data,
        orderId: '${order['id']}',
        fulfilledByLineId: (result['quantities'] as Map).map(
          (key, value) => MapEntry('$key', (value as num).toDouble()),
        ),
        paid: (result['paid'] as num).toDouble(),
        paymentMode: '${result['paymentMode']}',
        createdAt: DateTime.now(),
        dueDate: result['dueDate'] as DateTime,
        actor: '${currentUser['username'] ?? 'Owner'}',
        costAllocations: costAllocations,
      );
      await _persistTransactionSnapshot(outcome.data);
      _notice(
        '${order['number']} partially or fully fulfilled as ${outcome.number}. Stock, balances, and accounting were posted.',
      );
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (error) {
      _notice('Could not fulfill this order. $error');
    }
  }

  Future<void> _cancelBusinessOrder(Map order) async {
    if (!_can(order['kind'] == 'sale' ? 'sales' : 'purchases')) {
      _notice('Your account cannot cancel this order.');
      return;
    }
    if (!await _confirmDelete(
      'Cancel remaining quantities on ${order['number']}?',
    )) {
      return;
    }
    try {
      final outcome = cancelOrder(
        source: data,
        orderId: '${order['id']}',
        actor: '${currentUser['username'] ?? 'Owner'}',
      );
      await _persistTransactionSnapshot(outcome.data);
      _notice(
        '${outcome.number} cancelled. Previously invoiced quantities remain recorded.',
      );
    } on FormatException catch (error) {
      _notice(error.message);
    }
  }

  Future<void> _showBusinessOrder(Map order) => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(
        '${order['number']} · ${order['kind'] == 'sale' ? 'Sales order' : 'Purchase order'}',
      ),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${order['contact']} · ${order['status']}'),
              if ('${order['sourceQuotationNumber'] ?? ''}'.isNotEmpty)
                Text('From quotation ${order['sourceQuotationNumber']}'),
              Text('Order total ${_money(_number(order['amount']))}'),
              if (order['expectedDate'] != null)
                Text('Expected ${_date(order['expectedDate'])}'),
              const Divider(),
              for (final line
                  in (order['items'] as List? ?? const []).whereType<Map>())
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${line['product']} × ${line['quantity']} ${line['unit']}',
                  ),
                  subtitle: Text(
                    'Fulfilled ${line['fulfilledQuantity'] ?? 0} · remaining ${_number(line['quantity']) - _number(line['fulfilledQuantity'])} · ${_money(_number(line['unitPrice']))} each',
                  ),
                  trailing: Text(
                    _money(
                      _number(line['quantity']) * _number(line['unitPrice']) -
                          _number(line['discount']),
                    ),
                  ),
                ),
              if ('${order['note'] ?? ''}'.trim().isNotEmpty)
                Text('Note: ${order['note']}'),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  Future<void> _recordDocument(String kind) async {
    final isSale = kind == 'Sales';
    if (!_can(isSale ? 'sales' : 'purchases')) {
      _notice('Your account cannot create this record.');
      return;
    }
    final contacts = (data['contacts'] as List)
        .where((e) => e['type'] == (isSale ? 'Customer' : 'Supplier'))
        .toList();
    final products = data['products'] as List;
    final registrations = gstRegistrationsForBusiness(data['business'] as Map);
    if (products.isEmpty || contacts.isEmpty) {
      _notice(
        'Add at least one product and ${isSale ? 'customer' : 'supplier'} first.',
      );
      return;
    }
    String contactId = contacts.first['id'];
    String productId = products.first['id'];
    String businessGstin = registrations.isEmpty
        ? ''
        : '${registrations.first['gstin']}';
    final baseCode = baseCurrencyCode(data);
    final availableCurrencies = configuredCurrencyCodes(data);
    String voucherCurrency = baseCode;
    final exchangeRateText = TextEditingController(text: '1');
    double? selectedRate() {
      final rate = double.tryParse(exchangeRateText.text.trim());
      return rate != null && rate.isFinite && rate > 0 ? rate : null;
    }

    var priceSource = isSale ? 'Product default' : 'Supplier cost';
    double selectedBasePrice() {
      if (isSale) {
        final selected = resolveSalePrice(data, customerId: contactId,
          productId: productId, at: DateTime.now());
        priceSource = selected.source;
        return selected.price;
      }
      priceSource = 'Supplier cost';
      return _number(products.cast<Map>().firstWhere((row) => row['id'] == productId)['cost']);
    }
    String selectedPriceText() {
      final base = selectedBasePrice();
      final rate = selectedRate();
      return voucherCurrency == baseCode || rate == null
          ? '$base'
          : '${convertBaseToForeign(amount: base, exchangeRate: rate, currency: voucherCurrency)}';
    }

    final qty = TextEditingController(text: '1');
    final unitPrice = TextEditingController(
      text: selectedPriceText(),
    );
    final discount = TextEditingController(text: '0');
    final paid = TextEditingController(text: '0');
    final eCommerceGstin = TextEditingController();
    final lineItems = <TransactionLineInput>[];
    String paymentMode = 'Credit';
    DateTime dueDate = DateTime.now().add(const Duration(days: 30));
    String eCommerceLiability = '';
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text('New ${isSale ? 'sale' : 'purchase'}'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (registrations.isNotEmpty) ...[
                    DropdownButtonFormField<String>(
                      initialValue: businessGstin,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'GST registration for this document',
                      ),
                      items: registrations
                          .map(
                            (registration) => DropdownMenuItem(
                              value: '${registration['gstin']}',
                              child: Text(
                                '${registration['name']} · ${registration['gstin']}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (value) => refresh(() {
                        if (value != null) businessGstin = value;
                      }),
                    ),
                    const SizedBox(height: 12),
                  ],
                  DropdownButtonFormField<String>(
                    initialValue: contactId,
                    decoration: InputDecoration(
                      labelText: isSale ? 'Customer' : 'Supplier',
                    ),
                    items: contacts
                        .map<DropdownMenuItem<String>>(
                          (c) => DropdownMenuItem(
                            value: c['id'],
                            child: Text(c['name']),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => refresh(() {
                      contactId = v!;
                      unitPrice.text = selectedPriceText();
                    }),
                  ),
                  const SizedBox(height: 12),
                  if (availableCurrencies.length > 1) ...[
                    DropdownButtonFormField<String>(
                      initialValue: voucherCurrency,
                      decoration: const InputDecoration(
                        labelText: 'Voucher currency',
                      ),
                      items: availableCurrencies
                          .map(
                            (code) => DropdownMenuItem(
                              value: code,
                              child: Text(code),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value == null) return;
                        refresh(() {
                          voucherCurrency = value;
                          lineItems.clear();
                          double? rate;
                          if (value == baseCode) {
                            rate = 1;
                          } else {
                            try {
                              rate = exchangeRateForDate(
                                data: data,
                                currency: value,
                                date: DateTime.now(),
                              );
                            } on FormatException {
                              rate = null;
                            }
                          }
                          exchangeRateText.text = rate?.toString() ?? '';
                          unitPrice.text = selectedPriceText();
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: exchangeRateText,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: '1 $voucherCurrency in $baseCode',
                        helperText:
                            'Saved on this voucher; all accounting posts in $baseCode.',
                      ),
                      onChanged: (_) => refresh(() {}),
                    ),
                    const SizedBox(height: 12),
                  ],
                  DropdownButtonFormField<String>(
                    initialValue: productId,
                    decoration: const InputDecoration(labelText: 'Product'),
                    items: products
                        .map<DropdownMenuItem<String>>(
                          (p) => DropdownMenuItem(
                            value: p['id'],
                            child: Text('${p['name']} · stock ${p['stock']}'),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      refresh(() {
                        productId = v!;
                        unitPrice.text = selectedPriceText();
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: qty,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Quantity',
                          ),
                          onChanged: (_) => refresh(() {}),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: unitPrice,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Unit price ($voucherCurrency)',
                          ),
                          onChanged: (_) => refresh(() => priceSource = 'Manual override'),
                        ),
                      ),
                    ],
                  ),
                  Text('Price source: $priceSource'),
                  const SizedBox(height: 12),
                  TextField(
                    controller: discount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Line discount',
                    ),
                    onChanged: (_) => refresh(() {}),
                  ),
                  if (isSale) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: eCommerceLiability,
                      decoration: const InputDecoration(
                        labelText: 'E-commerce supply (optional)',
                        helperText: 'For GSTR-1 Table 14 review',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: '',
                          child: Text('Not through an operator'),
                        ),
                        DropdownMenuItem(
                          value: 'TCS',
                          child: Text('Operator collects TCS under section 52'),
                        ),
                        DropdownMenuItem(
                          value: '9(5)',
                          child: Text('Operator pays tax under section 9(5)'),
                        ),
                      ],
                      onChanged: (value) =>
                          refresh(() => eCommerceLiability = value ?? ''),
                    ),
                    if (eCommerceLiability.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: eCommerceGstin,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(
                          labelText: 'E-commerce operator GSTIN',
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () {
                        final quantity = double.tryParse(qty.text.trim());
                        final price = double.tryParse(unitPrice.text.trim());
                        final lineDiscount = double.tryParse(
                          discount.text.trim(),
                        );
                        if (quantity == null ||
                            price == null ||
                            lineDiscount == null ||
                            !quantity.isFinite ||
                            !price.isFinite ||
                            !lineDiscount.isFinite ||
                            quantity <= 0 ||
                            price < 0 ||
                            lineDiscount < 0 ||
                            lineDiscount > quantity * price) {
                          _notice('Check the quantity, price, and discount.');
                          return;
                        }
                        lineItems.add(
                          TransactionLineInput(
                            productId: productId,
                            quantity: quantity,
                            unitPrice: price,
                            discount: lineDiscount,
                            priceSource: priceSource,
                          ),
                        );
                        refresh(() {
                          qty.clear();
                          discount.text = '0';
                          unitPrice.text = selectedPriceText();
                        });
                      },
                      icon: const Icon(Icons.add),
                      label: Text(
                        'Add product${lineItems.isEmpty ? '' : ' (${lineItems.length} added)'}',
                      ),
                    ),
                  ),
                  if (lineItems.isNotEmpty)
                    ...lineItems.asMap().entries.map((entry) {
                      final line = entry.value;
                      final item = products.firstWhere(
                        (p) => p['id'] == line.productId,
                      );
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${item['name']} × ${line.quantity}'),
                        subtitle: Text(
                          '${_money(line.quantity * line.unitPrice - line.discount)} before tax · ${line.priceSource ?? 'Price not tagged'}',
                        ),
                        trailing: IconButton(
                          tooltip: 'Remove product',
                          onPressed: () =>
                              refresh(() => lineItems.removeAt(entry.key)),
                          icon: const Icon(Icons.close),
                        ),
                      );
                    }),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: paymentMode,
                    decoration: const InputDecoration(
                      labelText: 'Payment mode',
                    ),
                    items: const ['Cash', 'Bank', 'UPI', 'Credit']
                        .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                        .toList(),
                    onChanged: (v) =>
                        refresh(() => paymentMode = v ?? 'Credit'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: paid,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Paid now',
                      helperText: 'Leave 0 to record the amount as due',
                    ),
                    onChanged: (_) => refresh(() {
                      final entered = double.tryParse(paid.text.trim());
                      if (entered != null &&
                          entered > 0 &&
                          paymentMode == 'Credit') {
                        paymentMode = 'Cash';
                      }
                    }),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final selected = await showDatePicker(
                        context: ctx,
                        initialDate: dueDate,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (selected != null) refresh(() => dueDate = selected);
                    },
                    icon: const Icon(Icons.event_outlined),
                    label: Text(
                      'Due date: ${_date(dueDate.toIso8601String())}',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Builder(
                    builder: (_) {
                      TransactionPreview? preview;
                      String? previewError;
                      try {
                        final previewLines = [...lineItems];
                        if (qty.text.trim().isNotEmpty) {
                          final currentQty = double.tryParse(qty.text.trim());
                          final currentPrice = double.tryParse(
                            unitPrice.text.trim(),
                          );
                          final currentDiscount = double.tryParse(
                            discount.text.trim(),
                          );
                          if (currentQty == null ||
                              currentPrice == null ||
                              currentDiscount == null) {
                            throw const FormatException(
                              'Enter valid quantity, price, and discount values.',
                            );
                          }
                          previewLines.add(
                            TransactionLineInput(
                              productId: productId,
                              quantity: currentQty,
                              unitPrice: currentPrice,
                              discount: currentDiscount,
                            ),
                          );
                        }
                        preview = calculateTransactionPreview(
                          data: data,
                          kind: isSale ? 'sale' : 'purchase',
                          contactId: contactId,
                          businessGstin: businessGstin,
                          lines: previewLines,
                          currencyCode: voucherCurrency,
                          exchangeRate: selectedRate() ?? 0,
                        );
                      } on FormatException catch (error) {
                        previewError = error.message;
                      }
                      final paidAmount = double.tryParse(paid.text.trim());
                      final paidValid =
                          paidAmount != null &&
                          paidAmount.isFinite &&
                          paidAmount >= 0;
                      Widget row(
                        String label,
                        double amount, {
                        bool bold = false,
                      }) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(label),
                            Text(
                              _money(amount),
                              style: bold
                                  ? const TextStyle(fontWeight: FontWeight.bold)
                                  : null,
                            ),
                          ],
                        ),
                      );
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: preview == null
                              ? Text(
                                  previewError ??
                                      'Add a product to preview the bill.',
                                  style: TextStyle(
                                    color: previewError == null
                                        ? muted
                                        : Theme.of(context).colorScheme.error,
                                  ),
                                )
                              : Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      'Bill summary',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall,
                                    ),
                                    const SizedBox(height: 6),
                                    row('Taxable value', preview.subtotal),
                                    if (preview.discount > 0)
                                      row('Discount', preview.discount),
                                    row('CGST', preview.cgst),
                                    row('SGST', preview.sgst),
                                    row('IGST', preview.igst),
                                    row('Total tax', preview.tax),
                                    const Divider(height: 12),
                                    row('Total', preview.total, bold: true),
                                    if (paidValid) ...[
                                      row('Paid now', paidAmount),
                                      if (paidAmount <= preview.total)
                                        row(
                                          'Balance due',
                                          preview.total - paidAmount,
                                          bold: true,
                                        )
                                      else
                                        Text(
                                          'Paid now cannot exceed the bill total.',
                                          style: TextStyle(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .error,
                                          ),
                                        ),
                                    ] else
                                      Text(
                                        'Enter a valid paid amount.',
                                        style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error,
                                        ),
                                      ),
                                  ],
                                ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final currentQty = double.tryParse(qty.text.trim());
                final currentPrice = double.tryParse(unitPrice.text.trim());
                final currentDiscount = double.tryParse(discount.text.trim());
                final paidAmount = double.tryParse(paid.text.trim());
                final lines = [...lineItems];
                if (qty.text.trim().isNotEmpty) {
                  if (currentQty == null ||
                      currentPrice == null ||
                      currentDiscount == null ||
                      !currentQty.isFinite ||
                      !currentPrice.isFinite ||
                      !currentDiscount.isFinite ||
                      currentQty <= 0 ||
                      currentPrice < 0 ||
                      currentDiscount < 0 ||
                      currentDiscount > currentQty * currentPrice) {
                    _notice('Check the quantity, price, and discount.');
                    return;
                  }
                  lines.add(
                    TransactionLineInput(
                      productId: productId,
                      quantity: currentQty,
                      unitPrice: currentPrice,
                      discount: currentDiscount,
                    ),
                  );
                }
                if (lines.isEmpty) {
                  _notice('Add at least one product.');
                  return;
                }
                if (paidAmount == null ||
                    !paidAmount.isFinite ||
                    paidAmount < 0) {
                  _notice('Enter a valid paid amount.');
                  return;
                }
                if (paidAmount > 0 && paymentMode == 'Credit') {
                  _notice('Choose Cash, Bank, or UPI for money paid now.');
                  return;
                }
                try {
                  final bill = calculateTransactionPreview(
                    data: data,
                    kind: isSale ? 'sale' : 'purchase',
                    contactId: contactId,
                    businessGstin: businessGstin,
                    lines: lines,
                    currencyCode: voucherCurrency,
                    exchangeRate: selectedRate() ?? 0,
                  );
                  final paidBase = convertForeignToBase(
                    amount: paidAmount,
                    exchangeRate: selectedRate() ?? 0,
                    baseCurrency: baseCode,
                  );
                  if (paidBase > bill.total + 0.02) {
                    _notice('Paid now cannot exceed the bill total.');
                    return;
                  }
                } on FormatException catch (error) {
                  _notice(error.message);
                  return;
                }
                Navigator.pop(ctx, {
                  'contactId': contactId,
                  'businessGstin': businessGstin,
                  'lines': lines,
                  'currencyCode': voucherCurrency,
                  'exchangeRate': selectedRate() ?? 0,
                  'productId': lines.first.productId,
                  'qty': lines.first.quantity,
                  'price': lines.first.unitPrice,
                  'paid': paidAmount,
                  'paymentMode': paymentMode,
                  'dueDate': dueDate,
                  'eCommerceGstin': eCommerceGstin.text.trim().toUpperCase(),
                  'eCommerceLiability': eCommerceLiability,
                });
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    qty.dispose();
    unitPrice.dispose();
    discount.dispose();
    paid.dispose();
    exchangeRateText.dispose();
    eCommerceGstin.dispose();
    if (result == null) return;
    var costAllocations = <Map<String, dynamic>>[];
    if (isSale) {
      final transactionLines = (result['lines'] as List)
          .cast<TransactionLineInput>();
      final preview = calculateTransactionPreview(
        data: data,
        kind: 'sale',
        contactId: '${result['contactId']}',
        businessGstin: '${result['businessGstin'] ?? ''}',
        lines: transactionLines,
        currencyCode: '${result['currencyCode']}',
        exchangeRate: _number(result['exchangeRate']),
      );
      final selectedAllocations = await _chooseCostAllocations(
        total: preview.subtotal,
        title: 'Allocate sales income',
      );
      if (selectedAllocations == null || !mounted) return;
      costAllocations = selectedAllocations;
    }
    try {
      final outcome = createTransaction(
        data,
        TransactionInput(
          kind: isSale ? 'sale' : 'purchase',
          contactId: result['contactId'],
          productId: result['productId'],
          quantity: result['qty'],
          unitPrice: result['price'],
          paid: result['paid'],
          createdAt: DateTime.now(),
          actor: currentUser['username'] ?? 'Owner',
          lines: (result['lines'] as List).cast<TransactionLineInput>(),
          paymentMode: result['paymentMode'] as String,
          dueDate: result['dueDate'] as DateTime,
          businessGstin: result['businessGstin'] as String?,
          eCommerceGstin: result['eCommerceGstin'] as String?,
          eCommerceLiability: result['eCommerceLiability'] as String?,
          costAllocations: costAllocations,
          currencyCode: '${result['currencyCode']}',
          exchangeRate: _number(result['exchangeRate']),
        ),
      );
      await _persistTransactionSnapshot(outcome.data);
      _notice(
        '${outcome.number} saved for ${_money(outcome.total)}. Stock and balance updated together.',
      );
    } on FormatException catch (e) {
      _notice(e.message);
    } catch (e) {
      _notice(
        'Could not save. Your previous stock and balance are unchanged. $e',
      );
    }
  }

  Future<void> _persistTransactionSnapshot(
    Map<String, dynamic> snapshot,
  ) async {
    final currentDeviceId = '${data['syncDeviceId'] ?? ''}'.trim();
    final deviceId = currentDeviceId.isEmpty ? _id() : currentDeviceId;
    snapshot.putIfAbsent('syncSequence', () => 0);
    snapshot.putIfAbsent('syncEvents', () => <dynamic>[]);
    snapshot.putIfAbsent('syncVersions', () => <String, dynamic>{});
    snapshot.putIfAbsent('syncTombstones', () => <String, dynamic>{});
    snapshot.putIfAbsent('syncConflicts', () => <dynamic>[]);
    snapshot.putIfAbsent('syncResolutions', () => <dynamic>[]);
    appendSyncChanges(
      before: data,
      after: snapshot,
      deviceId: deviceId,
      changedAt: DateTime.now(),
    );
    final target = workspace;
    if (target == null) throw StateError('The workspace is locked.');
    await target.save(snapshot);
    if (!mounted || workspace != target || !ready) return;
    data = snapshot;
    if (mounted) setState(() {});
  }

  Future<void> _recordReturn(String kind) async {
    if (!_can(kind == 'sale' ? 'sales' : 'purchases')) {
      _notice('Your account cannot record this return.');
      return;
    }
    final records = (data[kind == 'sale' ? 'sales' : 'purchases'] as List)
        .where((r) => r['isReturn'] != true && r['legacyImported'] != true)
        .toList();
    if (records.isEmpty) {
      _notice('There are no documents to return yet.');
      return;
    }
    final selection = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) {
        String selected = records.first['id'].toString();
        final quantities = <String, double>{};
        return StatefulBuilder(
          builder: (ctx, refresh) {
            final record = records.firstWhere((r) => r['id'] == selected);
            final items =
                (record['items'] as List?)?.cast<Map>() ??
                [
                  {
                    'product': record['product'],
                    'productId': record['productId'],
                    'quantity': record['quantity'],
                  },
                ];
            final returned = (data['returns'] as List)
                .where((r) => r['originalId'] == record['id'])
                .expand((r) => (r['items'] as List).cast<Map>())
                .fold<Map<String, double>>({}, (sum, line) {
                  final productId = '${line['productId']}';
                  sum[productId] =
                      (sum[productId] ?? 0) + _number(line['quantity']);
                  return sum;
                });
            return AlertDialog(
              title: Text(
                kind == 'sale' ? 'Return a sale' : 'Return a purchase',
              ),
              content: SizedBox(
                width: 440,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: selected,
                      decoration: const InputDecoration(
                        labelText: 'Original document',
                      ),
                      items: records
                          .map<DropdownMenuItem<String>>(
                            (r) => DropdownMenuItem(
                              value: r['id'].toString(),
                              child: Text(
                                '${r['number']} · ${r['contact']} · ${_money(_number(r['amount']))}',
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => refresh(() => selected = v!),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      kind == 'sale'
                          ? 'This returns the remaining quantities from the invoice to stock.'
                          : 'This returns remaining purchased quantities and removes them from stock.',
                    ),
                    const SizedBox(height: 12),
                    ...items.map((line) {
                      final key = '${line['productId']}';
                      final left =
                          (_number(line['quantity']) - (returned[key] ?? 0))
                              .clamp(0, double.infinity);
                      final quantity = quantities[key] ?? 0;
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${line['product']} · left $left'),
                        trailing: SizedBox(
                          width: 150,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              IconButton(
                                tooltip: 'Decrease return quantity',
                                onPressed: quantity <= 0
                                    ? null
                                    : () => refresh(
                                        () => quantities[key] = (quantity - 1)
                                            .clamp(0, double.infinity)
                                            .toDouble(),
                                      ),
                                icon: const Icon(Icons.remove_circle_outline),
                              ),
                              Text('$quantity'),
                              IconButton(
                                tooltip: 'Increase return quantity',
                                onPressed: quantity >= left
                                    ? null
                                    : () => refresh(
                                        () => quantities[key] = (quantity + 1)
                                            .clamp(0, left)
                                            .toDouble(),
                                      ),
                                icon: const Icon(Icons.add_circle_outline),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, {
                    'id': selected,
                    'quantities': Map<String, double>.from(quantities),
                  }),
                  child: const Text('Save return'),
                ),
              ],
            );
          },
        );
      },
    );
    if (selection == null) return;
    final id = selection['id'] as String;
    final quantities = (selection['quantities'] as Map<String, double>?) ?? {};
    try {
      final outcome = createReturn(
        source: data,
        kind: kind,
        originalId: id,
        returnedQuantities: quantities,
        createdAt: DateTime.now(),
        actor: currentUser['username'] ?? 'Owner',
      );
      await _persistTransactionSnapshot(outcome.data);
      _notice('${outcome.number} saved for ${_money(outcome.total)}.');
    } on FormatException catch (e) {
      _notice(e.message);
    } catch (e) {
      _notice('The return could not be saved. $e');
    }
  }

  Future<void> _addProduct() async {
    if (!_can('editProducts')) {
      _notice('Your account cannot add products.');
      return;
    }
    final values = await _fieldsDialog(
      'Add product',
      [
        ('name', 'Product name'),
        ('sku', 'SKU / barcode'),
        ('hsn', 'HSN / SAC code'),
        ('category', 'Category'),
        ('unit', 'Unit (e.g. pcs, kg)'),
        ('cost', 'Purchase price (₹)'),
        ('price', 'Selling price (₹)'),
        ('stock', 'Opening stock'),
        ('minimum', 'Low stock alert at'),
        ('supplierLeadTimeDays', 'Supplier lead time (days)'),
        ('tax', 'GST rate (%)'),
        ('gstTreatment', 'GST treatment'),
      ],
      initial: const {'supplierLeadTimeDays': '14'},
      selectOptions: {'gstTreatment': gstTreatmentOptions},
    );
    if (values == null) return;
    final tax = _number(values['tax']);
    final treatment = values['gstTreatment'] ?? 'Taxable';
    if (values['name']!.isEmpty ||
        tax < 0 ||
        tax > 100 ||
        (treatment == 'Taxable' && tax == 0) ||
        (treatment != 'Taxable' && tax != 0) ||
        _number(values['stock']) < 0 ||
        _number(values['cost']) < 0 ||
        _number(values['price']) < 0 ||
        _number(values['supplierLeadTimeDays']) < 0 ||
        _number(values['supplierLeadTimeDays']) > 365) {
      _notice(
        'Enter a name, valid prices and stock, a positive GST rate for taxable products or 0 for nil-rated/exempt/non-GST products, and lead time up to 365 days.',
      );
      return;
    }
    final sku = values['sku']!.trim().toLowerCase();
    if (sku.isNotEmpty &&
        (data['products'] as List).any(
          (p) => '${p['sku']}'.trim().toLowerCase() == sku,
        )) {
      _notice('That SKU or barcode is already in use.');
      return;
    }
    final draft = _draft();
    (draft['products'] as List).insert(0, {
      'id': _id(),
      ...values,
      'cost': _number(values['cost']),
      'averageCost': _number(values['cost']),
      'price': _number(values['price']),
      'stock': _number(values['stock']),
      'minimum': _number(values['minimum']),
      'supplierLeadTimeDays': _number(values['supplierLeadTimeDays']),
      'tax': _number(values['tax']),
    });
    final openingStock = _number(values['stock']);
    if (openingStock > 0) {
      (draft['stockMovements'] as List).insert(0, {
        'id': '${_id()}-opening',
        'product': values['name'],
        'productId': (draft['products'] as List).first['id'],
        'type': 'Opening stock',
        'quantity': openingStock,
        'before': 0,
        'after': openingStock,
        'reference': 'Opening balance',
        'date': DateTime.now().toIso8601String(),
        'user': currentUser['username'] ?? 'Owner',
      });
      (draft['journals'] as List).insert(0, {
        'id': 'OPENING-STOCK-${_id()}',
        'reference': 'Opening stock · ${values['name']}',
        'date': DateTime.now().toIso8601String(),
        'user': currentUser['username'] ?? 'Owner',
        'entries': [
          {
            'account': 'Inventory',
            'debit': _number(values['stock']) * _number(values['cost']),
            'credit': 0,
          },
          {
            'account': 'Opening balance',
            'debit': 0,
            'credit': _number(values['stock']) * _number(values['cost']),
          },
        ],
      });
    }
    await _commit(draft, action: 'Product added', detail: values['name'] ?? '');
  }

  Future<void> _saveCrmChange(
    Map<String, dynamic> Function() build,
    String successMessage,
  ) async {
    if (!ready || workspace == null || !_can('editContacts') || _crmBusy) return;
    _crmBusy = true;
    try {
      await _persistTransactionSnapshot(build());
      _notice(successMessage);
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (error) {
      _notice('Could not save the contact change. Existing records were kept. $error');
    } finally {
      _crmBusy = false;
    }
  }

  Future<void> _addProspect() async {
    if (!_can('editContacts') || _crmBusy) return;
    final values = await _fieldsDialog('Add prospect', [
      ('name', 'Name'),
      ('phone', 'Phone number'),
    ]);
    if (values == null) return;
    await _saveCrmChange(() => saveCrmContact(data,
          id: _id(), name: values['name'] ?? '', phone: values['phone'] ?? '',
          actor: '${currentUser['username'] ?? 'Owner'}', at: DateTime.now()),
        'Prospect saved.');
  }

  Future<void> _updateLeadProfile(Map contact) async {
    if (!_can('editContacts') || _crmBusy || contact['type'] != 'Prospect') return;
    final values = await _fieldsDialog('Update lead', [
      ('status', 'Lead status'),
      ('followUpDate', 'Follow-up date (YYYY-MM-DD; optional)'),
      ('lostReason', 'Lost reason (required when lost)'),
    ], initial: {
      'status': '${contact['leadStatus'] ?? 'New'}',
      'followUpDate': '${contact['followUpDate'] ?? ''}',
      'lostReason': '${contact['lostReason'] ?? ''}',
    }, selectOptions: const {
      'status': ['New', 'Qualified', 'Lost', 'Converted'],
    });
    if (values == null) return;
    await _saveCrmChange(() => updateLead(data,
          contactId: '${contact['id']}', status: values['status'] ?? '',
          followUpDate: values['followUpDate'] ?? '',
          lostReason: values['lostReason'] ?? '',
          actor: '${currentUser['username'] ?? 'Owner'}', at: DateTime.now()),
        'Lead updated.');
  }

  Future<void> _addContactInteraction(Map contact) async {
    if (!_can('editContacts') || _crmBusy) return;
    final values = await _fieldsDialog('Record interaction', [
      ('kind', 'Interaction type'),
      ('note', 'Note'),
      ('followUpDate', 'Next follow-up (YYYY-MM-DD; optional)'),
    ], initial: {
      'kind': 'Note',
      'followUpDate': '${contact['followUpDate'] ?? ''}',
    }, selectOptions: const {
      'kind': ['Note', 'Call', 'Meeting', 'Message'],
    });
    if (values == null) return;
    await _saveCrmChange(() => addCrmInteraction(data,
          contactId: '${contact['id']}', kind: values['kind'] ?? '',
          note: values['note'] ?? '', followUpDate: values['followUpDate'] ?? '',
          actor: '${currentUser['username'] ?? 'Owner'}', at: DateTime.now()),
        'Interaction saved.');
  }

  Future<void> _addContact() async {
    if (!_can('editContacts')) {
      _notice('Your account cannot add customers or suppliers.');
      return;
    }
    final values = await _fieldsDialog(
      'Add person',
      [
        ('name', 'Name'),
        ('phone', 'Phone number'),
        ('address', 'Address'),
        ('location', 'City/location'),
        ('pincode', 'PIN code'),
        ('gstin', 'GSTIN'),
        ('gstState', 'GST state code (e.g. 07)'),
        ('balance', 'Opening due (₹)'),
        ('creditLimit', 'Credit limit (₹; 0 = no limit)'),
        ('interestEnabled', 'Interest calculation'),
        ('interestRate', 'Annual interest rate (%)'),
        ('interestRatePeriods', 'Rate changes (YYYY-MM-DD=rate; ...)'),
        ('interestGraceDays', 'Grace days after due date'),
        ('interestCalculationFrom', 'Calculate from'),
        ('interestDayBasis', 'Day-count basis'),
      ],
      selectType: true,
      initial: const {
        'interestRate': '0',
        'interestRatePeriods': '',
        'interestGraceDays': '0',
        'interestCalculationFrom': 'Due date',
        'interestDayBasis': '365 days',
      },
      selectOptions: const {
        'interestEnabled': ['Disabled', 'Enabled'],
        'interestCalculationFrom': ['Due date', 'Invoice date'],
        'interestDayBasis': ['365 days', '360 days'],
      },
    );
    if (values == null) return;
    if (contactPhoneConflict(data, values['phone'] ?? '')) {
      _notice('A contact with this phone already exists. Open that person instead.');
      return;
    }
    final creditLimit = _number(values['creditLimit']);
    final interestRate = double.tryParse(values['interestRate'] ?? '') ?? -1;
    final interestGraceDays =
        int.tryParse(values['interestGraceDays'] ?? '') ?? -1;
    List<Map<String, dynamic>> interestRatePeriods;
    try {
      interestRatePeriods = parseInterestRatePeriods(
        values['interestRatePeriods'],
      );
    } on FormatException catch (error) {
      _notice(error.message);
      return;
    }
    if (values['name']!.isEmpty ||
        _number(values['balance']) < 0 ||
        !creditLimit.isFinite ||
        creditLimit < 0 ||
        !interestRate.isFinite ||
        interestRate < 0 ||
        interestRate > 1000 ||
        interestGraceDays < 0 ||
        interestGraceDays > 3650 ||
        (values['interestEnabled'] == 'Enabled' && interestRate <= 0)) {
      _notice(
        'Enter a name, valid opening balance, credit limit, and interest terms. Enabled interest needs a rate above 0%; grace days must be from 0 to 3650.',
      );
      return;
    }
    final type = values.remove('_type');
    final contactValues = Map<String, String>.from(values)
      ..remove('interestEnabled')
      ..remove('interestRate')
      ..remove('interestRatePeriods')
      ..remove('interestGraceDays')
      ..remove('interestCalculationFrom')
      ..remove('interestDayBasis');
    final draft = _draft();
    (draft['contacts'] as List).insert(0, {
      'id': _id(),
      ...contactValues,
      'creditLimit': creditLimit,
      'interestSettings': {
        'enabled': values['interestEnabled'] == 'Enabled',
        'annualRate': interestRate,
        'ratePeriods': interestRatePeriods,
        'graceDays': interestGraceDays,
        'calculateFrom': values['interestCalculationFrom'] ?? 'Due date',
        'dayBasis': values['interestDayBasis'] == '360 days' ? 360 : 365,
      },
      'type': type,
      'balance': type == 'Supplier'
          ? -_number(values['balance']).abs()
          : _number(values['balance']).abs(),
    });
    final openingBalance = _number(values['balance']).abs();
    if (openingBalance > 0) {
      final receivable = type == 'Customer';
      (draft['journals'] as List).insert(0, {
        'id': 'OPENING-${_id()}',
        'reference': 'Opening balance · ${values['name']}',
        'date': DateTime.now().toIso8601String(),
        'user': currentUser['username'] ?? 'Owner',
        'entries': receivable
            ? [
                {
                  'account': 'Accounts receivable',
                  'debit': openingBalance,
                  'credit': 0,
                },
                {
                  'account': 'Opening balance',
                  'debit': 0,
                  'credit': openingBalance,
                },
              ]
            : [
                {
                  'account': 'Opening balance',
                  'debit': openingBalance,
                  'credit': 0,
                },
                {
                  'account': 'Accounts payable',
                  'debit': 0,
                  'credit': openingBalance,
                },
              ],
      });
    }
    await _commit(draft, action: '$type added', detail: values['name'] ?? '');
  }

  Future<void> _editBusinessProfile() async {
    if (!_can('settings')) {
      _notice('Your account cannot change business settings.');
      return;
    }
    final business = (data['business'] as Map?)?.cast<String, dynamic>() ?? {};
    final values = await _fieldsDialog('Business profile', [
      ('name', 'Business name'),
      ('owner', 'Owner name'),
      ('phone', 'Phone'),
      ('address', 'Address'),
      ('location', 'City/location'),
      ('pincode', 'PIN code'),
      ('gstin', 'GSTIN'),
      ('gstState', 'GST state code (e.g. 07)'),
      ('currency', 'Currency code (e.g. INR)'),
      ('financialYearStart', 'Financial year start month (1–12)'),
    ], initial: business);
    if (values == null) return;
    final month = int.tryParse(values['financialYearStart'] ?? '') ?? 4;
    if (values['name']!.trim().isEmpty || month < 1 || month > 12) {
      _notice('Enter a business name and a financial year month from 1 to 12.');
      return;
    }
    final draft = _draft();
    final currency = (values['currency'] ?? 'INR').trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      _notice('Enter a 3-letter currency code, such as INR.');
      return;
    }
    final existingCurrency = baseCurrencyCode(data);
    final hasPostedAmounts =
        (data['sales'] as List? ?? const []).isNotEmpty ||
        (data['purchases'] as List? ?? const []).isNotEmpty ||
        (data['payments'] as List? ?? const []).isNotEmpty ||
        (data['journals'] as List? ?? const []).isNotEmpty;
    if (currency != existingCurrency && hasPostedAmounts) {
      _notice(
        'The base currency is locked after the first accounting entry. Create a new business workspace to use a different base currency.',
      );
      return;
    }
    draft['business'] = {
      ...business,
      ...values,
      'financialYearStart': month,
      'currency': currency,
    };
    businessName = values['name']!;
    activeCurrency = currency;
    await _commit(
      draft,
      action: 'Business profile updated',
      detail: values['name']!,
    );
  }

  Future<void> _chooseBusinessLogo() async {
    if (!_can('settings')) {
      _notice('Your account cannot change business settings.');
      return;
    }
    final remove = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Quotation logo'),
        content: const Text('Choose a PNG or JPEG logo, or remove the current logo.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Remove logo')),
          FilledButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Choose image')),
        ],
      ),
    );
    if (remove == null) return;
    String? encoded;
    if (!remove) {
      final chosen = await openFile(acceptedTypeGroups: const [
        XTypeGroup(label: 'Logo image', extensions: ['png', 'jpg', 'jpeg']),
      ]);
      if (chosen == null) return;
      try {
        final bytes = await chosen.readAsBytes();
        if (bytes.length > 512000) throw const FormatException('Logo exceeds 500 KB.');
        final decoded = img.decodeImage(bytes);
        if (decoded == null || decoded.width * decoded.height > 4000000) {
          throw const FormatException('Choose an image up to 4 megapixels.');
        }
        final resized = img.copyResize(decoded, width: decoded.width > 480 ? 480 : decoded.width);
        final png = img.encodePng(resized);
        if (png.length > 512000) throw const FormatException('Logo exceeds 500 KB after conversion.');
        encoded = base64Encode(png);
      } catch (error) {
        _notice('Could not use this logo. $error');
        return;
      }
    }
    if (!_can('settings')) return;
    final draft = _draft();
    final business = Map<String, dynamic>.from(draft['business'] as Map);
    if (encoded == null) { business.remove('logoPng'); } else { business['logoPng'] = encoded; }
    draft['business'] = business;
    await _commit(draft, action: 'Business logo updated', detail: encoded == null ? 'Removed' : 'Configured');
  }

  Future<void> _manageExchangeRates() async {
    if (!_can('settings')) {
      _notice('Your account cannot manage exchange rates.');
      return;
    }
    final today = DateTime.now();
    final values = await _fieldsDialog(
      'Add foreign exchange rate',
      [
        ('currency', 'Foreign currency code (e.g. USD)'),
        ('rate', '1 foreign unit in ${baseCurrencyCode(data)}'),
        ('effectiveDate', 'Effective date (YYYY-MM-DD)'),
      ],
      initial: {
        'currency': 'USD',
        'rate': '',
        'effectiveDate':
            '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}',
      },
    );
    if (values == null) return;
    final code = values['currency']!.trim().toUpperCase();
    final rate = double.tryParse(values['rate']!.trim());
    final date = DateTime.tryParse(values['effectiveDate']!.trim());
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(code) ||
        rate == null ||
        !rate.isFinite ||
        rate <= 0 ||
        date == null) {
      _notice('Enter a three-letter currency, positive rate, and valid date.');
      return;
    }
    final draft = _draft();
    final settings = Map<String, dynamic>.from(
      draft['settings'] as Map? ?? const {},
    );
    try {
      settings['exchangeRates'] = saveExchangeRate(
        existing: (settings['exchangeRates'] as List? ?? const [])
            .whereType<Map>()
            .toList(),
        currency: code,
        rate: rate,
        effectiveDate: date,
        recordedAt: DateTime.now(),
        actor: currentUser['username'] ?? 'Owner',
        baseCurrency: baseCurrencyCode(draft),
      );
    } on FormatException catch (error) {
      _notice(error.message);
      return;
    }
    draft['settings'] = settings;
    await _commit(
      draft,
      action: 'Foreign exchange rate saved',
      detail:
          '1 $code = ${_money(rate)} ${baseCurrencyCode(draft)} · ${values['effectiveDate']}',
    );
  }

  Future<void> _revalueForeignBalances() async {
    if (!_can('settings')) {
      _notice('Your account cannot post foreign-currency revaluations.');
      return;
    }
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: 'Select the balance-sheet revaluation date',
    );
    if (date == null) return;
    late final List<Map<String, dynamic>> rows;
    try {
      rows = foreignCurrencyRevaluationRows(
        data,
        asOf: date,
      ).where((row) => _number(row['adjustment']).abs() >= 0.01).toList();
    } on FormatException catch (error) {
      _notice(error.message);
      return;
    }
    if (rows.isEmpty) {
      _notice('No foreign-currency balances need revaluation on that date.');
      return;
    }
    if (!mounted) return;
    final base = baseCurrencyCode(data);
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Review foreign balance revaluation'),
        content: SizedBox(
          width: 560,
          height: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${_date(date.toIso8601String())} · ${rows.length} open documents · saved rates only. Posting updates A/R or A/P and the foreign-exchange gain/loss accounts in $base.',
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView(
                  children: rows.map((row) {
                    final delta = _number(row['adjustment']);
                    final label = delta > 0
                        ? (row['kind'] == 'Receivable'
                              ? 'receivable increase / gain'
                              : 'payable increase / loss')
                        : (row['kind'] == 'Receivable'
                              ? 'receivable decrease / loss'
                              : 'payable decrease / gain');
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${row['number']} · ${row['contact']} · ${row['kind']}',
                      ),
                      subtitle: Text(
                        '${row['currency']} ${_number(row['foreignOutstanding']).toStringAsFixed(2)} × ${_number(row['currentRate']).toStringAsFixed(6)} · $label',
                      ),
                      trailing: Text(_money(delta.abs())),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'This is an unrealized period-end journal. Later exchange-rate changes create a new adjustment; settlement records the realized difference.',
                style: TextStyle(color: muted, fontSize: 12),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Post revaluation'),
          ),
        ],
      ),
    );
    if (!mounted || accepted != true) return;
    try {
      final result = postForeignCurrencyRevaluation(
        source: data,
        asOf: date,
        actor: '${currentUser['username'] ?? 'Owner'}',
      );
      if (result.rows.isEmpty) {
        _notice('No revaluation journal was required.');
        return;
      }
      await _commit(
        result.data,
        action: 'Foreign balances revalued',
        detail:
            '${result.reference} · ${result.rows.length} documents · ${_money(result.totalAdjustment)} net A/R and A/P adjustment',
      );
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (error) {
      _notice('The revaluation was not saved. $error');
    }
  }

  Future<void> _configureWhatsApp() async {
    if (!_can('settings')) {
      _notice('Your account cannot change reminder settings.');
      return;
    }
    final storedSettings = (data['settings'] as Map?)?['whatsapp'] as Map?;
    final settings = storedSettings == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(storedSettings);
    settings.putIfAbsent('apiVersion', () => 'v26.0');
    settings.putIfAbsent('language', () => 'en');
    settings.putIfAbsent('dueTemplate', () => 'payment_reminder');
    settings.putIfAbsent(
      'overdueTemplate',
      () => settings['dueTemplate'] ?? 'payment_reminder',
    );
    settings.putIfAbsent('reorderTemplate', () => 'stock_reorder');
    final schedules = settings['reminderSchedules'] as Map? ?? const {};
    final dueSchedule = schedules['customerDue'] as Map? ?? settings;
    final overdueSchedule = schedules['overdue'] as Map? ?? const {};
    final initialSettings = <String, dynamic>{
      ...settings,
      'customerDueMode':
          dueSchedule['mode'] ?? dueSchedule['reminderMode'] ?? 'Weekly',
      'customerDueDay': dueSchedule['day'] ?? dueSchedule['reminderDay'] ?? 1,
      'customerDueTime':
          dueSchedule['time'] ?? dueSchedule['reminderTime'] ?? '09:00',
      'customerDueAt': dueSchedule['at'] ?? dueSchedule['reminderAt'] ?? '',
      'overdueMode': overdueSchedule['mode'] ?? 'Disabled',
      'overdueDay': overdueSchedule['day'] ?? 1,
      'overdueTime': overdueSchedule['time'] ?? '09:00',
      'overdueAt': overdueSchedule['at'] ?? '',
    };
    final values = await _fieldsDialog(
      'WhatsApp Business API setup',
      [
        ('apiVersion', 'Meta Graph API version (e.g. v26.0)'),
        ('phoneNumberId', 'WhatsApp phone number ID'),
        ('accessToken', 'Permanent access token'),
        ('language', 'Approved template language code'),
        (
          'dueTemplate',
          'Approved balance template (3: name, amount, business + date)',
        ),
        (
          'overdueTemplate',
          'Approved overdue template (3: name, amount, business + date)',
        ),
        (
          'reorderTemplate',
          'Approved reorder template (3: business + date, product, qty)',
        ),
        ('customerDueMode', 'Customer balance reminders'),
        ('customerDueDay', 'Balance weekly day (1=Mon … 7=Sun)'),
        ('customerDueTime', 'Balance weekly time (24-hour HH:MM)'),
        ('customerDueAt', 'Balance one-time date/time (YYYY-MM-DD HH:MM)'),
        ('overdueMode', 'Overdue invoice reminders'),
        ('overdueDay', 'Overdue weekly day (1=Mon … 7=Sun)'),
        ('overdueTime', 'Overdue weekly time (24-hour HH:MM)'),
        ('overdueAt', 'Overdue one-time date/time (YYYY-MM-DD HH:MM)'),
      ],
      initial: initialSettings,
      obscureFields: const {'accessToken'},
      selectOptions: const {
        'customerDueMode': ['Weekly', 'One-time', 'Disabled'],
        'overdueMode': ['Disabled', 'Weekly', 'One-time'],
      },
    );
    if (values == null) return;
    final mode = values['customerDueMode'] ?? 'Weekly';
    Map<String, dynamic>? readSchedule(String prefix, Map old) {
      final scheduleMode = values['${prefix}Mode'] ?? 'Disabled';
      final day = int.tryParse(values['${prefix}Day'] ?? '1') ?? 1;
      final time = values['${prefix}Time'] ?? '';
      DateTime? customAt;
      if (scheduleMode == 'Weekly') {
        if (day < 1 ||
            day > 7 ||
            !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(time)) {
          _notice(
            'Choose a weekday from 1 to 7 and a valid time such as 09:30.',
          );
          return null;
        }
      } else if (scheduleMode == 'One-time') {
        customAt = DateTime.tryParse(
          (values['${prefix}At'] ?? '').trim().replaceFirst(' ', 'T'),
        );
        if (customAt == null || !customAt.isAfter(DateTime.now())) {
          _notice(
            'Enter a future local date and time, such as 2026-11-01 09:30.',
          );
          return null;
        }
      } else if (scheduleMode != 'Disabled') {
        _notice('Choose Disabled, Weekly, or One-time for each reminder type.');
        return null;
      }
      return {
        'mode': scheduleMode,
        'day': day,
        'time': time,
        'at': customAt?.toIso8601String() ?? '',
        if (old['lastSentSchedule'] != null)
          'lastSentSchedule': old['lastSentSchedule'],
        if (old['lastSentWeek'] != null) 'lastSentWeek': old['lastSentWeek'],
      };
    }

    final savedDueSchedule = readSchedule('customerDue', dueSchedule);
    if (savedDueSchedule == null) return;
    final savedOverdueSchedule = readSchedule('overdue', overdueSchedule);
    if (savedOverdueSchedule == null) return;
    final draft = _draft();
    final allSettings =
        (draft['settings'] as Map?)?.cast<String, dynamic>() ??
        <String, dynamic>{};
    allSettings['whatsapp'] = {
      'apiVersion': values['apiVersion']!.trim(),
      'phoneNumberId': values['phoneNumberId']!.trim(),
      'accessToken': values['accessToken']!,
      'language': values['language']!.trim(),
      'dueTemplate': values['dueTemplate']!.trim(),
      'overdueTemplate': values['overdueTemplate']!.trim().isEmpty
          ? values['dueTemplate']!.trim()
          : values['overdueTemplate']!.trim(),
      'reorderTemplate': values['reorderTemplate']!.trim(),
      'reminderMode': mode,
      'reminderDay': savedDueSchedule['day'],
      'reminderTime': savedDueSchedule['time'],
      'reminderAt': savedDueSchedule['at'],
      'reminderSchedules': {
        'customerDue': savedDueSchedule,
        'overdue': savedOverdueSchedule,
      },
      'updatedAt': DateTime.now().toIso8601String(),
    };
    draft['settings'] = allSettings;
    // Never place credentials in the audit detail.
    await _commit(
      draft,
      action: 'WhatsApp settings updated',
      detail: 'API connection and customer due / overdue reminder schedules updated',
    );
    _notice('WhatsApp settings saved inside the encrypted workspace.');
    if (values['phoneNumberId']!.trim().isNotEmpty &&
        values['accessToken']!.trim().isNotEmpty) {
      try {
        final profile = await const WhatsAppCloudApi().verifyConnection(
          apiVersion: values['apiVersion']!.trim(),
          phoneNumberId: values['phoneNumberId']!.trim(),
          accessToken: values['accessToken']!.trim(),
        );
        if (!mounted) return;
        final displayNumber = profile['displayPhoneNumber'] ?? '';
        final verifiedName = profile['verifiedName'] ?? '';
        _notice(
          'WhatsApp connection verified${displayNumber.isEmpty ? '' : ' for $displayNumber'}${verifiedName.isEmpty ? '' : ' · $verifiedName'}. No message was sent.',
        );
      } catch (error) {
        if (!mounted) return;
        _notice(
          'Settings were saved, but WhatsApp could not verify the connection: ${_safeWhatsAppError(error)}',
        );
      }
    }
  }

  Future<void> _configureChequeLayout() async {
    if (!_can('settings')) return;
    final saved = (data['settings'] as Map?)?['chequeLayout'] as Map?;
    final values = await _fieldsDialog('Cheque alignment in millimetres', [
      ('widthMm', 'Paper width'), ('heightMm', 'Paper height'),
      for (final field in const {'payee':'Payee', 'date':'Date', 'words':'Amount in words', 'amount':'Amount in figures'}.entries) ...[
        ('${field.key}X', '${field.value} from left edge'),
        ('${field.key}Y', '${field.value} from top edge'),
      ],
    ], initial: {...defaultChequeLayout, ...?saved});
    if (values == null || !mounted || !_can('settings')) return;
    try {
      final layout = normalizedChequeLayout(values);
      final draft = _draft();
      (draft['settings'] as Map)['chequeLayout'] = layout;
      await _commit(draft, action: 'Cheque alignment saved', detail: '${layout['widthMm']} × ${layout['heightMm']} mm');
    } on FormatException catch (error) {
      _notice(error.message);
    }
  }

  bool _chequePrintBusy = false;

  Future<void> _printChequePayment(Map selected) async {
    if (_chequePrintBusy || !_can('payments')) return;
    _chequePrintBusy = true;
    final originalWorkspace = workspace;
    try {
      final payment = (data['payments'] as List).whereType<Map>().singleWhere(
        (row) => row['id'] == selected['id'] && row['type'] == 'Paid' &&
            row['paymentMode'] == 'Cheque' && row['legacyImported'] != true,
      );
      final layout = normalizedChequeLayout((data['settings'] as Map?)?['chequeLayout'] as Map?);
      final count = (payment['chequePrintCount'] as num?)?.toInt() ?? 0;
      final number = '${payment['chequeNumber']}';
      final approved = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: Text(count == 0 ? 'Print cheque $number?' : 'Reprint cheque $number?'),
        content: Text('${payment['chequePayee']} · ${baseCurrencyCode(data)} ${payment['amount']}\n${chequeDateLabel(payment['chequeDate'])}\nPrevious print jobs: $count. Load matching stationery and choose actual size in Windows.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Open printer dialog')),
        ],
      ));
      if (approved != true || !mounted || !ready || workspace != originalWorkspace || !_can('payments')) return;
      final bytes = await buildChequePrintPdf(business: data['business'], payment: payment, layout: layout);
      if (!mounted || !ready || workspace != originalWorkspace || !_can('payments')) return;
      final accepted = await Printing.layoutPdf(
        name: 'Cheque $number', dynamicLayout: false,
        format: PdfPageFormat(layout['widthMm']! * PdfPageFormat.mm, layout['heightMm']! * PdfPageFormat.mm),
        onLayout: (_) async => bytes,
      );
      if (!accepted || !mounted || !ready || workspace != originalWorkspace) return;
      final draft = _draft();
      final row = (draft['payments'] as List).whereType<Map>().singleWhere((p) => p['id'] == payment['id']);
      row['chequePrintCount'] = ((row['chequePrintCount'] as num?)?.toInt() ?? 0) + 1;
      await _commit(draft, action: 'Cheque submitted to printer', detail: 'Cheque $number · job ${row['chequePrintCount']}');
      _notice('Cheque submitted to the Windows printer.');
    } catch (error) {
      _notice('Check the Windows print queue before retrying. $error');
    } finally {
      _chequePrintBusy = false;
    }
  }

  Future<void> _configurePrinter() async {
    if (!_can('settings')) {
      _notice('Your account cannot change printer settings.');
      return;
    }
    List<Printer> printers;
    try {
      printers = await Printing.listPrinters();
    } catch (error) {
      if (!mounted) return;
      _notice('Could not read installed printers. $error');
      return;
    }
    if (!mounted) return;
    final currentPrinter = ((data['settings'] as Map?)?['printer'] as Map?)
        ?.cast<String, dynamic>();
    var receiptWidthMm = '${currentPrinter?['receiptWidthMm'] ?? 80}' == '58'
        ? 58
        : 80;
    final marginController = TextEditingController(
      text: '${currentPrinter?['thermalMarginMm'] ?? 4}',
    );
    String? marginError;
    final selected = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          void choose({
            required String url,
            required String name,
            required bool useDriverSettings,
          }) {
            final margin = double.tryParse(marginController.text.trim());
            if (margin == null || margin < 0 || margin > 8) {
              refresh(() => marginError = 'Enter a margin from 0 to 8 mm.');
              return;
            }
            Navigator.pop(ctx, {
              'url': url,
              'name': name,
              'useDriverSettings': useDriverSettings,
              'receiptWidthMm': receiptWidthMm,
              'thermalMarginMm': margin,
            });
          }

          return AlertDialog(
            title: const Text('Invoice printer and receipt paper'),
            content: SizedBox(
              width: 440,
              height: 470,
              child: Column(
                children: [
                  DropdownButtonFormField<int>(
                    initialValue: receiptWidthMm,
                    decoration: const InputDecoration(
                      labelText: 'Thermal receipt width',
                    ),
                    items: const [58, 80]
                        .map(
                          (width) => DropdownMenuItem(
                            value: width,
                            child: Text('$width mm roll'),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => refresh(() {
                      if (value != null) receiptWidthMm = value;
                    }),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: marginController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Thermal margin (mm)',
                      helperText: 'Set 0 to 8 mm for your printer',
                      errorText: marginError,
                    ),
                    onChanged: (_) => refresh(() => marginError = null),
                  ),
                  const Divider(height: 24),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Choose the printer',
                      style: Theme.of(ctx).textTheme.titleSmall,
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        ListTile(
                          leading: const Icon(Icons.print_outlined),
                          title: const Text('Ask each time'),
                          subtitle: const Text(
                            'Use the Windows printer picker.',
                          ),
                          trailing: (currentPrinter?['url'] ?? '') == ''
                              ? const Icon(Icons.check, color: green)
                              : null,
                          onTap: () => choose(
                            url: '',
                            name: 'Ask each time',
                            useDriverSettings: false,
                          ),
                        ),
                        if (printers.isEmpty)
                          const ListTile(
                            title: Text(
                              'No printers are currently available in Windows.',
                            ),
                          ),
                        for (final printer in printers)
                          ListTile(
                            leading: Icon(
                              printer.isAvailable
                                  ? Icons.print_outlined
                                  : Icons.print_disabled_outlined,
                            ),
                            title: Text(printer.name),
                            subtitle: Text(
                              [
                                if (printer.isDefault) 'Windows default',
                                if (!printer.isAvailable) 'Unavailable',
                                if (printer.location?.isNotEmpty == true)
                                  printer.location!,
                              ].join(' · '),
                            ),
                            trailing: currentPrinter?['url'] == printer.url
                                ? const Icon(Icons.check, color: green)
                                : null,
                            enabled: printer.isAvailable,
                            onTap: printer.isAvailable
                                ? () => choose(
                                    url: printer.url,
                                    name: printer.name,
                                    useDriverSettings: true,
                                  )
                                : null,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
    marginController.dispose();
    if (selected == null) return;
    final draft = _draft();
    final settings = Map<String, dynamic>.from(draft['settings'] as Map? ?? {});
    settings['printer'] = {
      if ('${selected['url'] ?? ''}'.isNotEmpty) 'url': selected['url'],
      'name': selected['name'],
      'useDriverSettings': selected['useDriverSettings'],
      'receiptWidthMm': selected['receiptWidthMm'],
      'thermalMarginMm': selected['thermalMarginMm'],
    };
    draft['settings'] = settings;
    final selectedUrl = '${selected['url'] ?? ''}';
    await _commit(
      draft,
      action: 'Invoice printer updated',
      detail:
          '${selected['name']} · ${selected['receiptWidthMm']} mm · ${selected['thermalMarginMm']} mm margin',
    );
    _notice(
      selectedUrl.isEmpty
          ? 'Invoices will use the Windows printer picker with the saved receipt width.'
          : 'Invoice printer and receipt layout saved.',
    );
  }

  bool _whatsAppBusy = false;

  void _startReminderScheduler() {
    _reminderTimer?.cancel();
    _reminderTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      _runWhatsAppScheduler();
    });
    _runWhatsAppScheduler();
  }

  Future<void> _runWhatsAppScheduler() async {
    if (!workspaceOpen ||
        !_whatsAppSchedulerAuthorized ||
        workspace == null ||
        _whatsAppBusy) {
      return;
    }
    _whatsAppBusy = true;
    try {
      await _retryWhatsAppQueue();
      final settings = ((data['settings'] as Map?)?['whatsapp'] as Map?)
          ?.cast<String, dynamic>();
      if (settings == null ||
          '${settings['phoneNumberId'] ?? ''}'.isEmpty ||
          '${settings['accessToken'] ?? ''}'.isEmpty) {
        return;
      }
      final now = DateTime.now();
      for (final reminderType in ['customerDue', 'overdue']) {
        final scheduleKey = dueReminderScheduleKey(
          settings,
          now,
          reminderType: reminderType,
        );
        if (scheduleKey == null) continue;
        final recipientHandling = <bool>[];
        final customers = (data['contacts'] as List)
            .where((c) => c['type'] == 'Customer' && _number(c['balance']) > 0)
            .toList();
        for (final customer in customers) {
          final overdue = reminderType == 'overdue'
              ? overdueBalanceForContact(
                  data,
                  contactId: '${customer['id']}',
                  now: now,
                )
              : null;
          if (reminderType == 'overdue' && (overdue ?? 0) <= 0) continue;
          final handled = await _sendDueReminder(
            customer,
            automatic: true,
            scheduleKey: scheduleKey,
            dueOverride: overdue,
            reminderLabel: reminderType == 'overdue'
                ? 'Overdue reminder'
                : 'Due reminder',
          );
          recipientHandling.add(handled);
        }
        if (!allReminderRecipientsHandled(recipientHandling)) continue;
        final draft = _draft();
        final allSettings = (draft['settings'] as Map).cast<String, dynamic>();
        final wa = (allSettings['whatsapp'] as Map).cast<String, dynamic>();
        final allSchedules =
            (wa['reminderSchedules'] as Map?)?.map(
              (key, value) => MapEntry('$key', value),
            ) ??
            <String, dynamic>{};
        final legacyDue = reminderType == 'customerDue'
            ? <String, dynamic>{
                'mode': wa['reminderMode'] ?? 'Weekly',
                'day': wa['reminderDay'] ?? 1,
                'time': wa['reminderTime'] ?? '09:00',
                'at': wa['reminderAt'] ?? '',
                if (wa['lastSentSchedule'] != null)
                  'lastSentSchedule': wa['lastSentSchedule'],
                if (wa['lastSentWeek'] != null)
                  'lastSentWeek': wa['lastSentWeek'],
              }
            : <String, dynamic>{'mode': 'Disabled'};
        final savedSchedule = Map<String, dynamic>.from(
          (allSchedules[reminderType] as Map?) ?? legacyDue,
        );
        savedSchedule['lastSentSchedule'] = scheduleKey;
        if (scheduleKey.contains(':weekly:')) {
          savedSchedule['lastSentWeek'] = isoWeekKey(now);
        }
        allSchedules[reminderType] = savedSchedule;
        wa['reminderSchedules'] = allSchedules;
        if (reminderType == 'customerDue') {
          wa['lastSentSchedule'] = scheduleKey;
          if (scheduleKey.startsWith('weekly:')) {
            wa['lastSentWeek'] = isoWeekKey(now);
          }
        }
        allSettings['whatsapp'] = wa;
        draft['settings'] = allSettings;
        await workspace!.save(draft);
        data = draft;
      }
    } finally {
      _whatsAppBusy = false;
    }
  }

  bool _whatsAppQueueRetrying = false;

  Future<void> _retryWhatsAppQueue() async {
    if (_whatsAppQueueRetrying) return;
    _whatsAppQueueRetrying = true;
    try {
      final settings = ((data['settings'] as Map?)?['whatsapp'] as Map?);
      if (settings == null ||
          '${settings['phoneNumberId'] ?? ''}'.isEmpty ||
          '${settings['accessToken'] ?? ''}'.isEmpty) {
        return;
      }
      final ids = (data['whatsappQueue'] as List? ?? const [])
          .whereType<Map>()
          .where((message) => isWhatsAppRetryDue(message))
          .map((message) => '${message['id'] ?? ''}')
          .where((id) => id.isNotEmpty)
          .toList();
      for (final id in ids) {
        final sendingDraft = _draft();
        final sending = (sendingDraft['whatsappQueue'] as List)
            .cast<Map>()
            .firstWhere((message) => '${message['id']}' == id);
        if (!claimWhatsAppQueueMessage(sending)) continue;
        await _commit(
          sendingDraft,
          action: 'WhatsApp message sending',
          detail: '${sending['contact'] ?? sending['recipient']}',
        );
        try {
          final sent = await _sendTemplate(sending);
          final updated = _draft();
          final queued = (updated['whatsappQueue'] as List)
              .cast<Map>()
              .firstWhere((message) => '${message['id']}' == id);
          acceptWhatsAppQueueMessage(queued, messageId: sent.messageId);
          await _commit(
            updated,
            action: 'WhatsApp message accepted',
            detail:
                '${queued['contact'] ?? queued['recipient']} · ${sent.messageId}',
          );
        } on WhatsAppApiException catch (error) {
          final updated = _draft();
          final queued = (updated['whatsappQueue'] as List)
              .cast<Map>()
              .firstWhere((message) => '${message['id']}' == id);
          if (error.isRetryable) {
            queueWhatsAppMessageAfterNetworkFailure(
              queued,
              retryDelay: error.retryAfter,
            );
            await _commit(
              updated,
              action: 'WhatsApp service retry scheduled',
              detail:
                  '${queued['contact'] ?? queued['recipient']} · HTTP ${error.statusCode} · next retry ${queued['nextAttemptAt']}',
            );
            return;
          }
          failWhatsAppQueueMessage(queued, _safeWhatsAppError(error));
          await _commit(
            updated,
            action: 'WhatsApp message failed',
            detail:
                '${queued['contact'] ?? queued['recipient']} · ${queued['error']}',
          );
        } on SocketException {
          final updated = _draft();
          final queued = (updated['whatsappQueue'] as List)
              .cast<Map>()
              .firstWhere((message) => '${message['id']}' == id);
          queueWhatsAppMessageAfterNetworkFailure(queued);
          await _commit(
            updated,
            action: 'WhatsApp message queued for retry',
            detail:
                '${queued['contact'] ?? queued['recipient']} · next retry ${queued['nextAttemptAt']}',
          );
          return;
        } on TimeoutException {
          final updated = _draft();
          final queued = (updated['whatsappQueue'] as List)
              .cast<Map>()
              .firstWhere((message) => '${message['id']}' == id);
          requireWhatsAppDeliveryReview(
            queued,
            'Timed out; check WhatsApp before retrying to avoid a duplicate.',
          );
          await _commit(
            updated,
            action: 'WhatsApp message needs review',
            detail: '${queued['contact'] ?? queued['recipient']}',
          );
          return;
        } catch (error) {
          final updated = _draft();
          final queued = (updated['whatsappQueue'] as List)
              .cast<Map>()
              .firstWhere((message) => '${message['id']}' == id);
          failWhatsAppQueueMessage(queued, _safeWhatsAppError(error));
          await _commit(
            updated,
            action: 'WhatsApp message failed',
            detail:
                '${queued['contact'] ?? queued['recipient']} · ${queued['error']}',
          );
        }
      }
    } finally {
      _whatsAppQueueRetrying = false;
    }
  }

  Future<void> _showWhatsAppHistory() async {
    final messages = (data['whatsappQueue'] as List).cast<Map>();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('WhatsApp message history'),
        content: SizedBox(
          width: 650,
          height: 420,
          child: messages.isEmpty
              ? const Center(child: Text('Messages will appear here.'))
              : ListView.builder(
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final message = messages[index];
                    final error = '${message['error'] ?? ''}';
                    return ListTile(
                      title: Text(
                        '${message['contact'] ?? message['recipient']} · ${message['type']}',
                      ),
                      subtitle: Text(
                        '${message['status']} · ${_date(message['createdAt'])}${error.isEmpty ? '' : '\n$error'}',
                      ),
                      trailing:
                          message['status'] == 'Failed' ||
                              message['status'] == 'Needs review'
                          ? TextButton(
                              onPressed: () async {
                                if (message['status'] == 'Needs review') {
                                  final checked = await showDialog<bool>(
                                    context: ctx,
                                    builder: (reviewContext) => AlertDialog(
                                      title: const Text('Check delivery first'),
                                      content: const Text(
                                        'WhatsApp may have accepted this message before the app lost its response. Retry only after checking WhatsApp and confirming it was not sent.',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () => Navigator.pop(
                                            reviewContext,
                                            false,
                                          ),
                                          child: const Text('Cancel'),
                                        ),
                                        FilledButton(
                                          onPressed: () => Navigator.pop(
                                            reviewContext,
                                            true,
                                          ),
                                          child: const Text('I checked; retry'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (checked != true) return;
                                }
                                final draft = _draft();
                                final item = (draft['whatsappQueue'] as List)
                                    .cast<Map>()
                                    .firstWhere(
                                      (m) => m['id'] == message['id'],
                                    );
                                item['status'] = 'Queued';
                                item.remove('nextAttemptAt');
                                item.remove('sendingSince');
                                item.remove('error');
                                await _commit(
                                  draft,
                                  action: 'WhatsApp retry queued',
                                  detail: '${item['contact']}',
                                );
                                await _retryWhatsAppQueue();
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                              child: Text(
                                message['status'] == 'Needs review'
                                    ? 'Review'
                                    : 'Retry',
                              ),
                            )
                          : null,
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<WhatsAppSendResult> _sendTemplate(Map message) async {
    final settings = ((data['settings'] as Map)['whatsapp'] as Map)
        .cast<String, dynamic>();
    return const WhatsAppCloudApi().sendTemplate(
      apiVersion: '${settings['apiVersion'] ?? 'v26.0'}',
      phoneNumberId: '${settings['phoneNumberId']}',
      accessToken: '${settings['accessToken']}',
      recipient: '${message['recipient']}',
      templateName: '${message['template']}',
      language: '${settings['language'] ?? 'en'}',
      bodyParameters: (message['parameters'] as List? ?? const [])
          .map((value) => '$value')
          .toList(),
    );
  }

  String _safeWhatsAppError(Object error) {
    if (error is SocketException) return 'Network unavailable';
    if (error is TimeoutException) {
      return 'Request timed out; verify delivery before retrying';
    }
    if (error is WhatsAppApiException) {
      return error.message.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
    }
    if (error is HttpException || error is FormatException) {
      return error
          .toString()
          .replaceFirst('HttpException: ', '')
          .replaceFirst('FormatException: ', '');
    }
    return 'Message could not be sent';
  }

  Future<bool> _sendDueReminder(
    Map contact, {
    bool automatic = false,
    String? scheduleKey,
    double? dueOverride,
    String reminderLabel = 'Due reminder',
  }) async {
    final due = dueOverride ?? _number(contact['balance']);
    if (due <= 0) {
      if (!automatic) _notice('This customer has no open balance.');
      return true;
    }
    final settings = ((data['settings'] as Map?)?['whatsapp'] as Map?)
        ?.cast<String, dynamic>();
    if (settings == null ||
        '${settings['phoneNumberId'] ?? ''}'.isEmpty ||
        '${settings['accessToken'] ?? ''}'.isEmpty) {
      if (!automatic) _notice('Set up WhatsApp API details in Settings first.');
      return !automatic;
    }
    final phone = '${contact['phone'] ?? ''}';
    if (phone.replaceAll(RegExp(r'\D'), '').length < 8) {
      if (!automatic) {
        _notice('Add a valid customer phone number with country code.');
      }
      return !automatic;
    }
    if (automatic &&
        scheduleKey != null &&
        (data['whatsappQueue'] as List).cast<Map>().any(
          (item) =>
              item['scheduleKey'] == scheduleKey &&
              item['contactId'] == contact['id'] &&
              item['type'] == reminderLabel,
        )) {
      return true;
    }
    final message = <String, dynamic>{
      'id': _id(),
      'contactId': contact['id'],
      'contact': contact['name'],
      'recipient': phone,
      'template': reminderTemplateName(
        settings,
        reminderType: reminderLabel == 'Overdue reminder'
            ? 'overdue'
            : 'customerDue',
      ),
      'parameters': customerDueTemplateParameters(
        customerName: '${contact['name']}',
        amount: due.toStringAsFixed(2),
        asOfDate: whatsappTemplateDate(DateTime.now()),
        businessName: businessName,
      ),
      'type': reminderLabel,
      'status': 'Queued',
      'scheduleKey': ?scheduleKey,
      'createdAt': DateTime.now().toIso8601String(),
    };
    final draft = _draft();
    (draft['whatsappQueue'] as List).insert(0, message);
    await _commit(
      draft,
      action: 'WhatsApp reminder queued',
      detail: '${contact['name']} · ${_money(due)}',
    );
    await _retryWhatsAppQueue();
    final status = (data['whatsappQueue'] as List).cast<Map>().firstWhere(
      (item) => item['id'] == message['id'],
    )['status'];
    if (!automatic) {
      _notice(switch (status) {
        'Accepted' => 'WhatsApp accepted the reminder for sending.',
        'Needs review' => 'Check WhatsApp before retrying this reminder.',
        'Failed' => 'WhatsApp could not send this reminder. Review its error in message history.',
        _ => 'The reminder is queued and will retry automatically while the app is open.',
      });
    }
    return true;
  }

  Future<void> _sendReorderMessage(Map product) async {
    if (!_can('reorder')) {
      _notice('Your account cannot send reorder requests.');
      return;
    }
    final suppliers = (data['contacts'] as List)
        .where((c) => c['type'] == 'Supplier')
        .toList();
    if (suppliers.isEmpty) {
      _notice('Add a supplier and phone number first.');
      return;
    }
    String supplierId = '${suppliers.first['id']}';
    final quantity = TextEditingController(
      text:
          '${_number(product['recommendedOrderQuantity']) > 0 ? product['recommendedOrderQuantity'] : (_number(product['minimum']) - _number(product['stock']) + 1).clamp(1, double.infinity)}',
    );
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text('Ask about ${product['name']}'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: supplierId,
                  decoration: const InputDecoration(labelText: 'Supplier'),
                  items: suppliers
                      .map<DropdownMenuItem<String>>(
                        (s) => DropdownMenuItem(
                          value: '${s['id']}',
                          child: Text(
                            '${s['name']} · ${s['phone'] ?? 'no phone'}',
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => refresh(() => supplierId = v!),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: quantity,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Quantity (${product['unit']})',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, {
                'supplierId': supplierId,
                'quantity': quantity.text,
              }),
              child: const Text('Send request'),
            ),
          ],
        ),
      ),
    );
    if (values == null) return;
    final count = _number(values['quantity']);
    if (count <= 0) {
      _notice('Enter a quantity greater than zero.');
      return;
    }
    final supplier = suppliers.firstWhere(
      (s) => s['id'] == values['supplierId'],
    );
    final settings = ((data['settings'] as Map?)?['whatsapp'] as Map?)
        ?.cast<String, dynamic>();
    if (settings == null ||
        '${settings['phoneNumberId'] ?? ''}'.isEmpty ||
        '${settings['accessToken'] ?? ''}'.isEmpty) {
      _notice('Set up WhatsApp API details in Settings first.');
      return;
    }
    if ('${supplier['phone'] ?? ''}'.replaceAll(RegExp(r'\D'), '').length < 8) {
      _notice('Add a valid supplier phone number with country code.');
      return;
    }
    final message = <String, dynamic>{
      'id': _id(),
      'contactId': supplier['id'],
      'contact': supplier['name'],
      'recipient': supplier['phone'],
      'template': settings['reorderTemplate'] ?? 'stock_reorder',
      'parameters': supplierReorderTemplateParameters(
        businessName: businessName,
        productName: '${product['name']}',
        quantity: count.toStringAsFixed(count == count.roundToDouble() ? 0 : 2),
        requestDate: whatsappTemplateDate(DateTime.now()),
      ),
      'type': 'Reorder request',
      'status': 'Queued',
      'productId': product['id'],
      'createdAt': DateTime.now().toIso8601String(),
    };
    final draft = _draft();
    (draft['whatsappQueue'] as List).insert(0, message);
    await _commit(
      draft,
      action: 'WhatsApp reorder queued',
      detail: '${supplier['name']} · ${product['name']} × $count',
    );
    await _retryWhatsAppQueue();
    final status = (data['whatsappQueue'] as List).cast<Map>().firstWhere(
      (item) => item['id'] == message['id'],
    )['status'];
    _notice(switch (status) {
      'Accepted' => 'WhatsApp accepted the reorder request.',
      'Needs review' => 'Check WhatsApp before retrying this request.',
      'Failed' => 'WhatsApp could not send this request. Review its error in message history.',
      _ => 'The reorder request is queued and will retry automatically while the app is open.',
    });
  }

  Future<void> _showLocalAiInfo() async {
    if (!_can('settings')) {
      _notice('Your account cannot view analytics settings.');
      return;
    }
    final settings = (data['settings'] as Map?) ?? const {};
    if (settings.containsKey('ai')) {
      final draft = _draft();
      (draft['settings'] as Map).remove('ai');
      await _commit(
        draft,
        action: 'Offline AI enabled',
        detail: 'Removed saved cloud AI connection settings and API key.',
      );
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Offline AI analytics'),
        content: const SizedBox(
          width: 480,
          child: Text(
            'Business questions and dashboard summaries are analyzed on this PC from your saved workspace. This feature has no API key or internet connection, does not send business data anywhere, and never changes records. It can explain sales and profit movement, recommend reorder quantities, find slow-moving products, list customer follow-ups, and summarize cash flow.',
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _askAI({String? initialQuestion}) async {
    if (!_can('reports')) {
      _notice('Your account cannot view business analytics.');
      return;
    }
    final question = TextEditingController(text: initialQuestion ?? '');
    final prompt = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ask local AI about your business'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Runs on this PC using saved business records. No API key or internet is used, nothing is sent outside the workspace, and records are never changed.',
              ),
              const SizedBox(height: 14),
              TextField(
                controller: question,
                autofocus: true,
                maxLength: 500,
                decoration: const InputDecoration(
                  hintText: 'Why did profit fall this month?',
                ),
                onSubmitted: (value) => Navigator.pop(ctx, value.trim()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, question.text.trim()),
            child: const Text('Analyze offline'),
          ),
        ],
      ),
    );
    question.dispose();
    if (!mounted || prompt == null || prompt.isEmpty) return;
    String answer;
    try {
      answer = const LocalAiAnalytics().answer(
        data: data,
        question: prompt,
        currency: activeCurrency,
      );
    } on FormatException catch (error) {
      answer = error.message;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Local business answer'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(child: SelectableText(answer)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _editProduct(Map product) async {
    if (!_can('editProducts')) return;
    final values = await _fieldsDialog(
      'Edit product',
      [
        ('name', 'Product name'),
        ('sku', 'SKU / barcode'),
        ('hsn', 'HSN / SAC code'),
        ('category', 'Category'),
        ('unit', 'Unit'),
        ('cost', 'Purchase price (₹)'),
        ('price', 'Selling price (₹)'),
        ('minimum', 'Low stock alert at'),
        ('supplierLeadTimeDays', 'Supplier lead time (days)'),
        ('tax', 'GST rate (%)'),
        ('gstTreatment', 'GST treatment'),
      ],
      initial: {
        ...product,
        'gstTreatment': gstTreatment(product),
        'supplierLeadTimeDays': product['supplierLeadTimeDays'] ?? 14,
      },
      selectOptions: {'gstTreatment': gstTreatmentOptions},
    );
    if (values == null) return;
    final tax = _number(values['tax']);
    final treatment = values['gstTreatment'] ?? 'Taxable';
    if (values['name']!.isEmpty ||
        tax < 0 ||
        tax > 100 ||
        (treatment == 'Taxable' && tax == 0) ||
        (treatment != 'Taxable' && tax != 0) ||
        _number(values['cost']) < 0 ||
        _number(values['price']) < 0 ||
        _number(values['minimum']) < 0 ||
        _number(values['supplierLeadTimeDays']) < 0 ||
        _number(values['supplierLeadTimeDays']) > 365) {
      _notice(
        'Enter valid prices, a positive GST rate for taxable products or 0 for nil-rated/exempt/non-GST products, and a lead time up to 365 days.',
      );
      return;
    }
    final sku = values['sku']!.trim().toLowerCase();
    if (sku.isNotEmpty &&
        (data['products'] as List).any(
          (p) =>
              p['id'] != product['id'] &&
              '${p['sku']}'.trim().toLowerCase() == sku,
        )) {
      _notice('That SKU or barcode is already in use.');
      return;
    }
    final draft = _draft();
    final updated = (draft['products'] as List).firstWhere(
      (p) => p['id'] == product['id'],
    );
    final oldName = updated['name'];
    for (final field in [
      'name',
      'sku',
      'hsn',
      'category',
      'unit',
      'gstTreatment',
    ]) {
      updated[field] = values[field] ?? '';
    }
    for (final field in [
      'cost',
      'price',
      'minimum',
      'supplierLeadTimeDays',
      'tax',
    ]) {
      updated[field] = _number(values[field]);
    }
    await _commit(
      draft,
      action: 'Product edited',
      detail: '$oldName → ${updated['name']}',
    );
  }

  Future<void> _deleteProduct(Map product) async {
    if (!_can('delete')) {
      _notice('Only the owner can delete records.');
      return;
    }
    if (productHasHistory(data, '${product['id']}') ||
        (data['orders'] as List? ?? const []).whereType<Map>().any(
          (order) =>
              order['status'] != 'Cancelled' &&
              order['status'] != 'Completed' &&
              (order['items'] as List? ?? const []).whereType<Map>().any(
                (line) => line['productId'] == product['id'],
              ),
        )) {
      _notice(
        'This product appears in a saved document, quotation, or stock history, so it cannot be deleted.',
      );
      return;
    }
    if (productHasOnHandStock(product)) {
      _notice('Adjust this product’s stock to zero before deleting it.');
      return;
    }
    if (!await _confirmDelete('Delete ${product['name']}?')) return;
    final draft = _draft();
    (draft['products'] as List).removeWhere((p) => p['id'] == product['id']);
    await _commit(draft, action: 'Product deleted', detail: product['name']);
  }

  Future<void> _editContact(Map contact) async {
    if (!_can('editContacts')) return;
    final interest = (contact['interestSettings'] as Map?) ?? const {};
    final values = await _fieldsDialog(
      'Edit ${contact['type'].toString().toLowerCase()}',
      [
        ('name', 'Name'),
        ('phone', 'Phone number'),
        ('address', 'Address'),
        ('location', 'City/location'),
        ('pincode', 'PIN code'),
        ('gstin', 'GSTIN'),
        ('gstState', 'GST state code (e.g. 07)'),
        ('creditLimit', 'Credit limit (₹; 0 = no limit)'),
        ('interestEnabled', 'Interest calculation'),
        ('interestRate', 'Annual interest rate (%)'),
        ('interestRatePeriods', 'Rate changes (YYYY-MM-DD=rate; ...)'),
        ('interestGraceDays', 'Grace days after due date'),
        ('interestCalculationFrom', 'Calculate from'),
        ('interestDayBasis', 'Day-count basis'),
      ],
      initial: {
        ...contact,
        'interestEnabled': interest['enabled'] == true ? 'Enabled' : 'Disabled',
        'interestRate': '${interest['annualRate'] ?? 0}',
        'interestRatePeriods': interestRatePeriodsText(interest['ratePeriods']),
        'interestGraceDays': '${interest['graceDays'] ?? 0}',
        'interestCalculationFrom': interest['calculateFrom'] == 'Invoice date'
            ? 'Invoice date'
            : 'Due date',
        'interestDayBasis': interest['dayBasis'] == 360
            ? '360 days'
            : '365 days',
      },
      selectOptions: const {
        'interestEnabled': ['Disabled', 'Enabled'],
        'interestCalculationFrom': ['Due date', 'Invoice date'],
        'interestDayBasis': ['365 days', '360 days'],
      },
    );
    if (values == null) return;
    if (contactPhoneConflict(data, values['phone'] ?? '', exceptId: '${contact['id']}')) {
      _notice('A contact with this phone already exists. Open that person instead.');
      return;
    }
    final creditLimit = _number(values['creditLimit']);
    final interestRate = double.tryParse(values['interestRate'] ?? '') ?? -1;
    final interestGraceDays =
        int.tryParse(values['interestGraceDays'] ?? '') ?? -1;
    List<Map<String, dynamic>> interestRatePeriods;
    try {
      interestRatePeriods = parseInterestRatePeriods(
        values['interestRatePeriods'],
      );
    } on FormatException catch (error) {
      _notice(error.message);
      return;
    }
    if (values['name']!.isEmpty ||
        !creditLimit.isFinite ||
        creditLimit < 0 ||
        !interestRate.isFinite ||
        interestRate < 0 ||
        interestRate > 1000 ||
        interestGraceDays < 0 ||
        interestGraceDays > 3650 ||
        (values['interestEnabled'] == 'Enabled' && interestRate <= 0)) {
      _notice('Enter a name and valid credit and interest terms.');
      return;
    }
    final draft = _draft();
    final updated = (draft['contacts'] as List).firstWhere(
      (p) => p['id'] == contact['id'],
    );
    final oldName = updated['name'];
    for (final field in [
      'name',
      'phone',
      'address',
      'gstin',
      'gstState',
      'location',
      'pincode',
    ]) {
      updated[field] = values[field] ?? '';
    }
    updated['creditLimit'] = creditLimit;
    updated['interestSettings'] = {
      'enabled': values['interestEnabled'] == 'Enabled',
      'annualRate': interestRate,
      'ratePeriods': interestRatePeriods,
      'graceDays': interestGraceDays,
      'calculateFrom': values['interestCalculationFrom'] ?? 'Due date',
      'dayBasis': values['interestDayBasis'] == '360 days' ? 360 : 365,
    };
    for (final record in [
      ...draft['sales'],
      ...draft['purchases'],
      ...draft['payments'],
      ...(draft['orders'] as List? ?? const []),
    ]) {
      if (record['contactId'] == contact['id'] ||
          record['contact'] == oldName) {
        record['contact'] = updated['name'];
      }
    }
    await _commit(
      draft,
      action: 'Contact edited',
      detail: '$oldName → ${updated['name']}',
    );
  }

  Future<void> _showContactProfile(Map contact) async {
    final history = contactTransactionHistory(contact, data);
    final contactBalance = _number(contact['balance']);
    final hasAdvance = contact['type'] == 'Supplier'
        ? contactBalance > 0
        : contactBalance < 0;
    final balanceLabel = hasAdvance ? 'Advance' : 'Balance';
    final creditLimit = contactCreditLimit(contact);
    final interestSettings = (contact['interestSettings'] as Map?) ?? const {};
    final interestSummary = interestSettings['enabled'] == true
        ? 'Interest ${_number(interestSettings['annualRate']).toStringAsFixed(2)}% p.a. · ${interestSettings['graceDays'] ?? 0} grace days · ${interestSettings['calculateFrom'] ?? 'Due date'}'
        : 'Interest calculation disabled';
    final creditExposure = contactCreditExposure(contact);
    final creditSummary = creditLimit == 0
        ? 'Credit limit: No limit'
        : 'Credit exposure ${_money(creditExposure)} / ${_money(creditLimit)} · '
              '${creditExposure > creditLimit ? 'Over by ${_money(creditExposure - creditLimit)}' : 'Available ${_money(creditLimit - creditExposure)}'}';
    final lastActivity = history.isEmpty
        ? 'No recorded activity'
        : _date(history.first['date']);
    final interactions = (contact['crmInteractions'] as List? ?? const []).whereType<Map>().toList();
    final profileAction = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${contact['name']} · ${contact['type']}'),
        content: SizedBox(
          width: 600,
          height: 500,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${contact['phone'] ?? 'No phone'} · GSTIN ${contact['gstin'] ?? '—'}',
              ),
              const SizedBox(height: 4),
              if (_can('reports')) ...[
                Text(
                  '$balanceLabel ${_money(contactBalance.abs())} · Last activity $lastActivity',
                ),
                const SizedBox(height: 4),
                Text(creditSummary),
                const SizedBox(height: 4),
                Text(interestSummary),
              ],
              if (contact['type'] == 'Prospect') ...[
                const SizedBox(height: 4),
                Text('Lead: ${contact['leadStatus'] ?? 'New'}${'${contact['lostReason'] ?? ''}'.isEmpty ? '' : ' · Lost reason: ${contact['lostReason']}'}'),
              ],
              if ('${contact['followUpDate'] ?? ''}'.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text('Next follow-up: ${contact['followUpDate']}'),
              ],
              const SizedBox(height: 14),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Notes and interactions', style: TextStyle(fontWeight: FontWeight.bold)),
                    if (interactions.isEmpty) const Text('No interactions recorded yet.'),
                    for (final entry in interactions)
                      ListTile(dense: true,
                        title: Text('${entry['kind']} · ${entry['note']}'),
                        subtitle: Text('${entry['at']} · ${entry['user']}')),
                    const SizedBox(height: 12),
                    if (_can('reports')) ...[
                      const Text('Transaction history', style: TextStyle(fontWeight: FontWeight.bold)),
                      if (history.isEmpty)
                        const Text('No transactions saved for this person yet.')
                      else _TableCard(
                          headers: const [
                            'Type',
                            'Reference',
                            'Date',
                            'Amount',
                          ],
                          rows: history
                              .map<List<String>>(
                                (h) => [
                                  '${h['type']}',
                                  '${h['reference']}',
                                  _date(h['date']),
                                  _money(_number(h['amount'])),
                                ],
                              )
                              .toList(),
                        ),
                    ],
                  ]),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          if (_can('reports') && contact['type'] == 'Customer' && _number(contact['balance']) > 0)
            TextButton.icon(
              onPressed: () async {
                await _sendDueReminder(contact);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              icon: const Icon(Icons.chat_outlined),
              label: const Text('Send due reminder'),
            ),
          if (_can('editContacts'))
            TextButton(onPressed: () => Navigator.pop(ctx, 'interaction'),
                child: const Text('Add note / interaction')),
          if (_can('editContacts') && contact['type'] == 'Prospect')
            TextButton(onPressed: () => Navigator.pop(ctx, 'lead'),
                child: const Text('Update lead')),
          if (_can('editContacts'))
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'edit'),
              child: const Text('Edit details'),
            ),
        ],
      ),
    );
    if (profileAction == 'edit') await _editContact(contact);
    if (profileAction == 'lead') await _updateLeadProfile(contact);
    if (profileAction == 'interaction') await _addContactInteraction(contact);
  }

  Future<void> _deleteContact(Map contact) async {
    if (!_can('delete')) {
      _notice('Only the owner can delete records.');
      return;
    }
    final inUse =
        [
          ...data['sales'],
          ...data['purchases'],
          ...data['payments'],
          ...(data['interestCharges'] as List? ?? const []),
          ...(data['orders'] as List? ?? const []),
          ...(data['quotations'] as List? ?? const []),
          ...(data['proformas'] as List? ?? const []),
          ...(data['customerPrices'] as List? ?? const []),
          ...(data['customerPriceListAssignments'] as List? ?? const []),
        ].any((r) => r['contactId'] == contact['id'] || r['customerId'] == contact['id']) ||
        (contact['balance'] as num? ?? 0) != 0 ||
        (contact['crmInteractions'] as List? ?? const []).isNotEmpty ||
        contact['leadStatus'] == 'Converted';
    if (inUse) {
      _notice(
        'This person has a balance, transaction, or CRM history, so they cannot be deleted.',
      );
      return;
    }
    if (!await _confirmDelete('Delete ${contact['name']}?')) return;
    final draft = _draft();
    (draft['contacts'] as List).removeWhere((p) => p['id'] == contact['id']);
    await _commit(draft, action: 'Contact deleted', detail: contact['name']);
  }

  Future<bool> _confirmDelete(String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Confirm delete'),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _addExpense() async {
    if (!_can('expenses')) {
      _notice('Your account cannot record expenses.');
      return;
    }
    if (!_can('expenses')) {
      _notice('Your account cannot record expenses.');
      return;
    }
    final values = await _fieldsDialog(
      'Record expense',
      [
        ('category', 'Category'),
        ('amount', 'Amount (₹)'),
        ('note', 'Note'),
        ('paymentMode', 'Paid by'),
      ],
      validators: {
        'amount': (value) {
          final amount = double.tryParse(value);
          return amount == null || !amount.isFinite || amount < 0.005
              ? 'Enter an amount of at least ₹0.01.' : null;
        },
      },
      selectOptions: {
        'category': const [
          'Rent',
          'Salary',
          'Electricity',
          'Transport',
          'Marketing',
          'Other',
        ],
        'paymentMode': const ['Cash', 'Bank', 'UPI'],
      },
    );
    if (values == null) return;
    final amount = double.tryParse(values['amount'] ?? '');
    if (amount == null || !amount.isFinite || amount <= 0) {
      _notice('Enter an expense amount greater than zero.');
      return;
    }
    final costAllocations = await _chooseCostAllocations(
      total: amount,
      title: 'Allocate ${values['category']} expense',
    );
    if (costAllocations == null || !mounted) return;
    try {
      final result = createExpense(
        data,
        ExpenseInput(
          category: values['category'] ?? '',
          amount: amount,
          paymentMode: values['paymentMode'] ?? '',
          createdAt: DateTime.now(),
          actor: '${currentUser['username'] ?? 'Owner'}',
          note: values['note'] ?? '',
          costAllocations: costAllocations,
        ),
      );
      await _commit(
        result.data,
        action: 'Expense recorded',
        detail:
            '${result.category} · ${_money(result.amount)} · ${values['paymentMode']}',
      );
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (error) {
      _notice(
        'Expense could not be saved. No ledger changes were applied. $error',
      );
    }
  }

  Future<void> _allocatePaymentAdvance(Map payment) async {
    if (!_can('payments')) {
      _notice('Your account cannot allocate payments.');
      return;
    }
    final direction = '${payment['type']}';
    final baseCode = baseCurrencyCode(data);
    final invoiceKey = direction == 'Received' ? 'sales' : 'purchases';
    final contactType = direction == 'Received' ? 'Customer' : 'Supplier';
    final availableInvoices = [
      ...(data[invoiceKey] as List).cast<Map>(),
      ...(data['interestCharges'] as List? ?? const []).whereType<Map>().where(
        (charge) => charge['contactType'] == contactType,
      ),
    ];
    final openInvoices = availableInvoices.where((invoice) {
      final invoiceCurrency = '${invoice['currency'] ?? baseCode}'
          .toUpperCase();
      if (invoiceCurrency != baseCode && invoice['foreignAmount'] == null) {
        return false;
      }
      final due = baseInvoiceOutstanding(invoice);
      return invoice['contactId'] == payment['contactId'] &&
          invoice['legacyImported'] != true &&
          due > 0;
    }).toList()..sort((a, b) => '${a['date']}'.compareTo('${b['date']}'));
    if (openInvoices.isEmpty) {
      _notice('This person has no open invoices for this advance.');
      return;
    }
    final selected = await showDialog<Set<String>>(
      context: context,
      builder: (ctx) {
        final selectedIds = <String>{};
        return StatefulBuilder(
          builder: (ctx, refresh) => AlertDialog(
            title: const Text('Apply advance to invoices'),
            content: SizedBox(
              width: 460,
              height: 360,
              child: ListView(
                children: openInvoices.map((invoice) {
                  final id = '${invoice['id']}';
                  final invoiceCurrency = '${invoice['currency'] ?? baseCode}'
                      .toUpperCase();
                  final due = invoiceCurrency == baseCode
                      ? baseInvoiceOutstanding(invoice)
                      : foreignInvoiceOutstanding(
                          invoice: invoice,
                          baseCurrency: baseCode,
                        );
                  return CheckboxListTile(
                    value: selectedIds.contains(id),
                    title: Text('${invoice['number']}'),
                    subtitle: Text(
                      '${_date(invoice['date'])} · open $invoiceCurrency ${due.toStringAsFixed(2)}',
                    ),
                    onChanged: (checked) => refresh(() {
                      if (checked == true) {
                        selectedIds.add(id);
                      } else {
                        selectedIds.remove(id);
                      }
                    }),
                  );
                }).toList(),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: selectedIds.isEmpty
                    ? null
                    : () => Navigator.pop(ctx, selectedIds),
                child: const Text('Apply advance'),
              ),
            ],
          ),
        );
      },
    );
    if (selected == null || selected.isEmpty) return;
    try {
      final result = applyPaymentAdvance(
        data,
        paymentId: '${payment['id']}',
        selectedInvoiceIds: selected,
        createdAt: DateTime.now(),
        actor: '${currentUser['username'] ?? 'Owner'}',
        journalId: _id(),
      );
      await _commit(
        result.data,
        action: 'Payment advance allocated',
        detail:
            '${payment['contact']} · ${_money(result.applied)} applied · ${_money(result.remaining)} remaining',
      );
      _notice('Advance applied to the selected invoices.');
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (error) {
      _notice('Advance could not be applied. No changes were saved. $error');
    }
  }

  bool _returnCreditBusy = false;

  Future<void> _manageReturnCredit() async {
    if (_returnCreditBusy) return;
    if (!_can('payments')) {
      _notice('Your account cannot use return credits.');
      return;
    }
    _returnCreditBusy = true;
    try {
      final credits = (data['returns'] as List).cast<Map>()
          .where((row) => availableReturnCredit(data, '${row['id']}') > 0).toList();
      if (credits.isEmpty) {
        _notice('There are no unapplied return credits.');
        return;
      }
      final credit = await showDialog<Map>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Choose return credit'),
          children: [
            for (final row in credits)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, row),
                child: Text('${row['number']} · ${row['contact']} · ${_money(availableReturnCredit(data, "${row['id']}"))}'),
              ),
          ],
        ),
      );
      if (credit == null || !mounted) return;
      final invoiceKey = credit['kind'] == 'sale' ? 'sales' : 'purchases';
      final invoices = (data[invoiceKey] as List).cast<Map>().where((row) =>
          row['contactId'] == credit['contactId'] && row['legacyImported'] != true &&
          baseInvoiceOutstanding(row) > 0).toList();
      final invoiceOptions = {
        for (final invoice in invoices)
          '${invoice['number']} · ${invoice['currency'] ?? baseCurrencyCode(data)}': invoice,
      };
      final values = await _fieldsDialog(
        'Use return credit',
        [('action', 'Action'), ('amount', 'Amount in business currency'),
         ('invoice', 'Invoice for application'), ('paymentMode', 'Refund account')],
        validateValues: (values) {
          final applying = values['action'] == 'Apply to invoice';
          final invoice = invoiceOptions[values['invoice']];
          if (applying && invoice == null) {
            return {'invoice': 'Choose an open invoice for this credit.'};
          }
          try {
            consumeReturnCredit(data,
              returnId: '${credit['id']}', operationId: 'preview-${_id()}',
              amount: double.tryParse(values['amount'] ?? '') ?? double.nan,
              createdAt: DateTime.now(), actor: '${currentUser['username'] ?? 'Owner'}',
              invoiceId: applying ? '${invoice!['id']}' : null,
              paymentMode: values['paymentMode'] ?? 'Bank');
            return {};
          } on FormatException catch (error) {
            return {'amount': error.message};
          }
        },
        selectOptions: {
          'action': ['Apply to invoice', 'Record refund'],
          'invoice': ['Choose an invoice', ...invoiceOptions.keys],
          'paymentMode': ['Bank', 'Cash', 'UPI'],
        },
      );
      if (values == null || !mounted) return;
      final applying = values['action'] == 'Apply to invoice';
      final invoice = invoiceOptions[values['invoice']];
      if (applying && invoice == null) {
        _notice('Choose an open invoice for the credit application.');
        return;
      }
      final draft = consumeReturnCredit(data,
          returnId: '${credit['id']}', operationId: _id(),
          amount: double.tryParse(values['amount'] ?? '') ?? double.nan,
          createdAt: DateTime.now(), actor: '${currentUser['username'] ?? 'Owner'}',
          invoiceId: applying ? '${invoice!['id']}' : null,
          paymentMode: values['paymentMode'] ?? 'Bank');
      await _commit(draft, action: applying ? 'Return credit applied' : 'Return credit refunded',
          detail: '${credit['number']} · ${values['amount']}');
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (error) {
      _notice('Return credit could not be saved. $error');
    } finally {
      _returnCreditBusy = false;
    }
  }

  Future<void> _addPayment() async {
    if (!_can('payments')) {
      _notice('Your account cannot record payments.');
      return;
    }
    if (!_can('payments')) {
      _notice('Your account cannot record payments.');
      return;
    }
    final people = data['contacts'] as List;
    if (people.isEmpty) {
      _notice('Add a customer or supplier first.');
      return;
    }
    final defaultPerson = people.cast<Map>().firstWhere(
      (p) => p['type'] == 'Customer',
      orElse: () => people.first as Map,
    );
    String person = '${defaultPerson['id']}';
    String type = defaultPerson['type'] == 'Supplier' ? 'Paid' : 'Received';
    String paymentMode = 'Cash';
    final baseCode = baseCurrencyCode(data);
    final availableCurrencies = configuredCurrencyCodes(data);
    String paymentCurrency = baseCode;
    final paymentRateText = TextEditingController(text: '1');
    double? paymentRate() {
      final rate = double.tryParse(paymentRateText.text.trim());
      return rate != null && rate.isFinite && rate > 0 ? rate : null;
    }

    final business = data['business'] as Map? ?? const {};
    final registrations = gstRegistrationsForBusiness(business);
    String advanceBusinessGstin = registrations.isEmpty
        ? '${business['gstin'] ?? ''}'
        : '${registrations.first['gstin']}';
    bool reportServiceAdvance = false;
    final serviceAdvanceRate = TextEditingController(text: '18');
    final serviceAdvanceTaxable = TextEditingController();
    final serviceAdvanceCess = TextEditingController(text: '0');
    final serviceAdvancePos = TextEditingController(
      text: '${defaultPerson['gstState'] ?? business['gstState'] ?? ''}',
    );
    Set<String> selectedInvoiceIds = {};
    var allocationChosen = false;
    final amount = TextEditingController();
    final note = TextEditingController();
    final chequeNumber = TextEditingController();
    final chequePayee = TextEditingController(text: '${defaultPerson['name']}');
    var chequeDate = DateTime.now();
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('Record payment'),
          content: SizedBox(
            width: 460,
            height: 620,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: person,
                    items: people
                        .map<DropdownMenuItem<String>>(
                          (p) => DropdownMenuItem(
                            value: p['id'],
                            child: Text('${p['name']} · ${p['type']}'),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => refresh(() {
                      person = v!;
                      selectedInvoiceIds = {};
                      allocationChosen = false;
                      final selectedPerson = people.cast<Map>().firstWhere(
                        (p) => '${p['id']}' == person,
                      );
                      type = selectedPerson['type'] == 'Supplier'
                          ? 'Paid'
                          : 'Received';
                      chequePayee.text = '${selectedPerson['name'] ?? ''}';
                      if (type != 'Paid' && paymentMode == 'Cheque') {
                        paymentMode = 'Cash';
                      }
                      serviceAdvancePos.text =
                          '${selectedPerson['gstState'] ?? business['gstState'] ?? ''}';
                    }),
                    decoration: const InputDecoration(labelText: 'Person'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: type,
                    items: const [
                      DropdownMenuItem(
                        value: 'Received',
                        child: Text('Money received'),
                      ),
                      DropdownMenuItem(
                        value: 'Paid',
                        child: Text('Money paid'),
                      ),
                    ],
                    onChanged: (v) => refresh(() {
                      type = v!;
                      selectedInvoiceIds = {};
                      allocationChosen = false;
                      if (type != 'Paid' && paymentMode == 'Cheque') {
                        paymentMode = 'Cash';
                      }
                    }),
                    decoration: const InputDecoration(labelText: 'Direction'),
                  ),
                  const SizedBox(height: 12),
                  if (availableCurrencies.length > 1) ...[
                    DropdownButtonFormField<String>(
                      initialValue: paymentCurrency,
                      items: availableCurrencies
                          .map(
                            (code) => DropdownMenuItem(
                              value: code,
                              child: Text(code),
                            ),
                          )
                          .toList(),
                      decoration: const InputDecoration(
                        labelText: 'Payment currency',
                      ),
                      onChanged: paymentMode == 'Cheque' ? null : (code) {
                        if (code == null) return;
                        refresh(() {
                          paymentCurrency = code;
                          if (code == baseCode) {
                            paymentRateText.text = '1';
                          } else {
                            try {
                              paymentRateText.text = exchangeRateForDate(
                                data: data,
                                currency: code,
                                date: DateTime.now(),
                              ).toString();
                            } on FormatException {
                              paymentRateText.clear();
                            }
                          }
                          selectedInvoiceIds = {};
                          allocationChosen = false;
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    if (paymentCurrency != baseCode)
                      TextField(
                        controller: paymentRateText,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: '1 $paymentCurrency in $baseCode',
                        ),
                        onChanged: (_) => refresh(() {}),
                      ),
                    if (paymentCurrency != baseCode) const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: amount,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Amount ($paymentCurrency)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: note,
                    decoration: const InputDecoration(
                      labelText: 'Note / invoice number',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: paymentMode,
                    items: [
                      'Cash',
                      'Bank',
                      'UPI',
                      if (type == 'Paid') 'Cheque',
                    ]
                        .map(
                          (mode) =>
                              DropdownMenuItem(value: mode, child: Text(mode)),
                        )
                        .toList(),
                    onChanged: (mode) => refresh(() {
                      paymentMode = mode ?? 'Cash';
                      if (paymentMode == 'Cheque') {
                        paymentCurrency = baseCode;
                        paymentRateText.text = '1';
                        selectedInvoiceIds = {};
                        allocationChosen = false;
                      }
                    }),
                    decoration: const InputDecoration(
                      labelText: 'Payment mode',
                    ),
                  ),
                  if (type == 'Paid' && paymentMode == 'Cheque') ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: chequeNumber,
                      decoration: const InputDecoration(
                        labelText: 'Cheque number',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: chequePayee,
                      decoration: const InputDecoration(
                        labelText: 'Payee name on cheque',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final chosen = await showDatePicker(
                            context: ctx,
                            initialDate: chequeDate,
                            firstDate: DateTime(1900),
                            lastDate: DateTime.now(),
                          );
                          if (chosen != null) {
                            refresh(() => chequeDate = chosen);
                          }
                        },
                        icon: const Icon(Icons.calendar_today_outlined),
                        label: Text(
                          'Cheque date: ${chequeDate.day.toString().padLeft(2, '0')}/${chequeDate.month.toString().padLeft(2, '0')}/${chequeDate.year}',
                        ),
                      ),
                    ),
                    const Text(
                      'Cheque payments use the base-currency Bank ledger. Future-dated cheques are not posted here.',
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ],
                  if (type == 'Received' && paymentCurrency == baseCode) ...[
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: reportServiceAdvance,
                      title: const Text('Track taxable service advance'),
                      subtitle: const Text(
                        'Use for a service advance received before its invoice. Ordinary dues and goods advances stay out of Table 11.',
                      ),
                      onChanged: (value) =>
                          refresh(() => reportServiceAdvance = value == true),
                    ),
                    if (reportServiceAdvance) ...[
                      if (registrations.length > 1)
                        DropdownButtonFormField<String>(
                          initialValue: advanceBusinessGstin,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Business GSTIN for this advance',
                          ),
                          items: registrations
                              .map(
                                (registration) => DropdownMenuItem(
                                  value: '${registration['gstin']}',
                                  child: Text(
                                    '${registration['name']} · ${registration['gstin']}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (value) => refresh(() {
                            if (value != null) advanceBusinessGstin = value;
                          }),
                        ),
                      TextField(
                        controller: serviceAdvancePos,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Place of supply state code',
                          helperText: 'Enter the two-digit GST state code.',
                        ),
                      ),
                      TextField(
                        controller: serviceAdvanceRate,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'GST rate (%)',
                          helperText:
                              'Enter the applicable rate for the service.',
                        ),
                      ),
                      TextField(
                        controller: serviceAdvanceTaxable,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Taxable advance value (₹)',
                          helperText: 'Amount excluding GST; must fit the unallocated receipt.',
                        ),
                      ),
                      TextField(
                        controller: serviceAdvanceCess,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Cess on advance (₹)',
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final invoiceKey = type == 'Received'
                            ? 'sales'
                            : 'purchases';
                        final contactType = type == 'Received'
                            ? 'Customer'
                            : 'Supplier';
                        final selectableInvoices = [
                          ...(data[invoiceKey] as List).cast<Map>(),
                          ...(data['interestCharges'] as List? ?? const [])
                              .whereType<Map>()
                              .where(
                                (charge) =>
                                    charge['contactType'] == contactType,
                              ),
                        ];
                        final openInvoices =
                            selectableInvoices.where((invoice) {
                              final invoiceCurrency =
                                  '${invoice['currency'] ?? baseCode}'
                                      .toUpperCase();
                              if (invoiceCurrency != baseCode &&
                                  invoice['foreignAmount'] == null) {
                                return false;
                              }
                              final due = baseInvoiceOutstanding(invoice);
                              return invoice['contactId'] == person &&
                                  invoice['legacyImported'] != true &&
                                  due > 0;
                            }).toList()..sort(
                              (a, b) =>
                                  '${a['date']}'.compareTo('${b['date']}'),
                            );
                        final chosen = await showDialog<Set<String>>(
                          context: ctx,
                          builder: (pickCtx) {
                            final pending = Set<String>.from(
                              selectedInvoiceIds,
                            );
                            return StatefulBuilder(
                              builder: (pickCtx, pickRefresh) => AlertDialog(
                                title: const Text('Choose invoices'),
                                content: SizedBox(
                                  width: 440,
                                  height: 340,
                                  child: openInvoices.isEmpty
                                      ? const Center(
                                          child: Text(
                                            'No open invoices for this person.',
                                          ),
                                        )
                                      : ListView(
                                          children: openInvoices.map((invoice) {
                                            final id = '${invoice['id']}';
                                            final invoiceCurrency =
                                                '${invoice['currency'] ?? baseCode}'
                                                    .toUpperCase();
                                            final outstanding =
                                                invoiceCurrency == baseCode
                                                ? baseInvoiceOutstanding(
                                                    invoice,
                                                  )
                                                : foreignInvoiceOutstanding(
                                                    invoice: invoice,
                                                    baseCurrency: baseCode,
                                                  );
                                            return CheckboxListTile(
                                              value: pending.contains(id),
                                              title: Text(
                                                '${invoice['number']}',
                                              ),
                                              subtitle: Text(
                                                '${_date(invoice['date'])} · open $invoiceCurrency ${outstanding.toStringAsFixed(2)}',
                                              ),
                                              onChanged: (checked) =>
                                                  pickRefresh(() {
                                                    if (checked == true) {
                                                      pending.add(id);
                                                    } else {
                                                      pending.remove(id);
                                                    }
                                                  }),
                                            );
                                          }).toList(),
                                        ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(pickCtx),
                                    child: const Text('Cancel'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.pop(pickCtx, pending),
                                    child: const Text('Use selection'),
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                        if (chosen != null) {
                          refresh(() {
                            selectedInvoiceIds = chosen;
                            allocationChosen = true;
                          });
                        }
                      },
                      icon: const Icon(Icons.checklist_outlined),
                      label: Text(
                        allocationChosen
                            ? '${selectedInvoiceIds.length} invoices selected'
                            : 'Choose invoices (optional)',
                      ),
                    ),
                  ),
                  Text(
                    allocationChosen
                        ? 'Any amount left over stays unallocated.'
                        : 'Without a selection, payments go to the oldest open invoices first.',
                    style: const TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, {
                'person': person,
                'type': type,
                'amount': amount.text,
                'currencyCode': paymentCurrency,
                'exchangeRate': paymentRate() ?? 0,
                'note': note.text,
                'paymentMode': paymentMode,
                'invoiceIds': selectedInvoiceIds.toList(),
                'allocationChosen': allocationChosen,
                'reportServiceAdvance': reportServiceAdvance,
                'advanceBusinessGstin': advanceBusinessGstin,
                'advancePlaceOfSupply': serviceAdvancePos.text.trim(),
                'advanceTaxRate': serviceAdvanceRate.text.trim(),
                'advanceTaxableValue': serviceAdvanceTaxable.text.trim(),
                'advanceCess': serviceAdvanceCess.text.trim(),
                if (type == 'Paid' && paymentMode == 'Cheque') ...{
                  'chequeNumber': chequeNumber.text,
                  'chequePayee': chequePayee.text,
                  'chequeDate': chequeDate.toIso8601String(),
                },
              }),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    final parsedAmount = double.tryParse('${result['amount']}');
    if (parsedAmount == null || !parsedAmount.isFinite || parsedAmount <= 0) {
      _notice('Enter an amount greater than zero.');
      return;
    }
    final currency = normalizeCurrencyCode('${result['currencyCode']}');
    final rate = currency == baseCode ? 1.0 : _number(result['exchangeRate']);
    if (!rate.isFinite || rate <= 0) {
      paymentRateText.dispose();
      _notice('Enter a positive exchange rate for this payment.');
      return;
    }
    final foreignValue = roundForeignAmount(parsedAmount, currency);
    final value = convertForeignToBase(
      amount: foreignValue,
      exchangeRate: rate,
      baseCurrency: baseCode,
    );
    if (foreignValue <= 0 || value <= 0) {
      paymentRateText.dispose();
      _notice('Payment must be at least one paisa.');
      return;
    }
    paymentRateText.dispose();
    final draft = _draft();
    final contact = (draft['contacts'] as List).firstWhere(
      (p) => p['id'] == result['person'],
    );
    if ((result['type'] == 'Received' && contact['type'] != 'Customer') ||
        (result['type'] == 'Paid' && contact['type'] != 'Supplier')) {
      _notice(
        'Use Money received for a customer or Money paid for a supplier.',
      );
      return;
    }
    final invoiceKey = result['type'] == 'Received' ? 'sales' : 'purchases';
    late final PaymentAllocationResult allocation;
    late final List<Map<String, dynamic>> paymentEntries;
    try {
      final candidates = [
        ...(draft[invoiceKey] as List).cast<Map>(),
        ...(draft['interestCharges'] as List? ?? const [])
            .whereType<Map>()
            .where((charge) => charge['contactType'] == contact['type']),
      ];
      final selectedIds = (result['invoiceIds'] as List? ?? const [])
          .map((id) => '$id')
          .toSet();
      allocation = allocateForeignPaymentToInvoices(
        invoices: candidates,
        contactId: '${contact['id']}',
        direction: '${result['type']}',
        amount: foreignValue,
        exchangeRate: rate,
        currency: currency,
        baseCurrency: baseCode,
        data: draft,
        asOf: DateTime.now(),
        selectedInvoiceIds: selectedIds,
        restrictToSelection: result['allocationChosen'] == true,
      );
      paymentEntries = foreignPaymentJournalEntries(
        direction: '${result['type']}',
        amount: value,
        allocated: allocation.allocations.fold<double>(
          0,
          (sum, item) => sum + _number(item['amount']),
        ),
        unallocated: allocation.unallocated,
        realizedFxGain: allocation.realizedFxGain,
        paymentMode: '${result['paymentMode']}',
      );
    } on FormatException catch (error) {
      _notice(error.message);
      return;
    }
    final balanceEffect =
        allocation.unallocated +
        allocation.allocations.fold<double>(
          0,
          (sum, item) => sum + _number(item['amount']),
        );
    contact['balance'] = _money(
      _number(contact['balance']) +
          (result['type'] == 'Received' ? -balanceEffect : balanceEffect),
    );
    Map<String, dynamic>? gstr1ServiceAdvance;
    if (result['reportServiceAdvance'] == true) {
      final pos = '${result['advancePlaceOfSupply']}'.trim().padLeft(2, '0');
      final rate = double.tryParse('${result['advanceTaxRate']}');
      final taxable = double.tryParse('${result['advanceTaxableValue']}');
      final cess = double.tryParse('${result['advanceCess']}');
      final businessGstin = '${result['advanceBusinessGstin']}'
          .trim()
          .toUpperCase();
      final unallocated = allocation.unallocated;
      if (result['type'] != 'Received' || unallocated <= 0) {
        _notice(
          'A reportable service advance must leave an unallocated customer receipt.',
        );
        return;
      }
      if (!isValidGstin(businessGstin) || gstnPlaceOfSupply(pos) == null) {
        _notice(
          'Choose a valid business GSTIN and place-of-supply state code.',
        );
        return;
      }
      if (rate == null ||
          !rate.isFinite ||
          rate <= 0 ||
          rate > 40 ||
          taxable == null ||
          !taxable.isFinite ||
          taxable <= 0 ||
          cess == null ||
          !cess.isFinite ||
          cess < 0) {
        _notice(
          'Enter a valid GST rate, taxable advance value, and cess amount.',
        );
        return;
      }
      final expectedReceipt =
          ((taxable + taxable * rate / 100 + cess) * 100).roundToDouble() / 100;
      if ((expectedReceipt - unallocated).abs() > 0.02) {
        _notice(
          'The taxable advance plus GST and cess must match the unallocated receipt. Split mixed receipts into separate payments.',
        );
        return;
      }
      gstr1ServiceAdvance = {
        'businessGstin': businessGstin,
        'placeOfSupply': pos,
        'taxRate': rate,
        'taxableValue': (taxable * 100).roundToDouble() / 100,
        'cess': (cess * 100).roundToDouble() / 100,
        'originalGrossValue': expectedReceipt,
        'adjustments': <Map<String, dynamic>>[],
      };
    }
    final paymentDate = DateTime.now().toIso8601String();
    Map<String, String> cheque = {};
    if (result['paymentMode'] == 'Cheque') {
      if (result['type'] != 'Paid' || currency != baseCode) {
        _notice('Choose a supplier payment in the business currency.');
        return;
      }
      try {
        cheque = validateChequeDetails(
          chequeNumber: '${result['chequeNumber'] ?? ''}', payee: '${result['chequePayee'] ?? ''}',
          chequeDate: '${result['chequeDate'] ?? ''}', amount: value,
          existingPayments: (draft['payments'] as List).whereType<Map>().toList(), now: DateTime.now(),
        );
      } on FormatException catch (error) {
        _notice(error.message);
        return;
      }
    }
    final paymentRecord = <String, dynamic>{
      ...cheque,
      'id': _id(),
      'contactId': contact['id'],
      'contact': contact['name'],
      'type': result['type'],
      'amount': value,
      if (currency != baseCode) ...{
        'currency': currency,
        'foreignAmount': foreignValue,
        'exchangeRate': rate,
        'foreignUnallocated': allocation.foreignUnallocated,
        'realizedFxGain': allocation.realizedFxGain,
      },
      'date': paymentDate,
      'note': result['note'],
      'allocations': allocation.allocations,
      'unallocated': allocation.unallocated,
      'paymentMode': result['paymentMode'],
      'createdBy': currentUser['username'] ?? 'Owner',
      'gstr1ServiceAdvance': ?gstr1ServiceAdvance,
    };
    (draft['payments'] as List).insert(0, paymentRecord);
    (draft['journals'] as List).insert(0, {
      'id': 'PAY-${_id()}',
      'reference': result['note'].toString().isEmpty
          ? 'Payment'
          : result['note'],
      'date': paymentDate,
      'user': currentUser['username'] ?? 'Owner',
      'sourceType': 'payment',
      'sourceId': paymentRecord['id'],
      'entries': paymentEntries,
    });
    await _commit(
      draft,
      action: 'Payment ${result['type'].toString().toLowerCase()}',
      detail:
          '${contact['name']} · $currency ${foreignValue.toStringAsFixed(2)} · ${_money(value)} $baseCode${allocation.realizedFxGain == 0 ? '' : ' · FX ${allocation.realizedFxGain > 0 ? 'gain' : 'loss'} ${_money(allocation.realizedFxGain.abs())}'}',
    );
  }

  Future<void> _recordInterestCharge(Map row) async {
    if (!_can('settings')) {
      _notice('Your account cannot post interest charges.');
      return;
    }
    final amount = _number(row['unpostedInterest']);
    if (!amount.isFinite || amount <= 0) {
      _notice('This invoice has no unposted interest.');
      return;
    }
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Record interest charge'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${row['contact']} · ${row['number']} · ${_money(amount)}'),
              const SizedBox(height: 12),
              const Text(
                'This records a separate customer receivable or supplier payable and a balanced interest journal. GST and TDS are not calculated in this journal; review the applicable tax treatment before recording.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Record charge'),
          ),
        ],
      ),
    );
    if (approved != true) return;
    final id = _id();
    final number = 'INT-${DateTime.now().millisecondsSinceEpoch}';
    try {
      final result = recordInterestCharge(
        data,
        documentId: '${row['documentId']}',
        createdAt: DateTime.now(),
        actor: '${currentUser['username'] ?? 'Owner'}',
        id: id,
        number: number,
      );
      await _commit(
        result.data,
        action: 'Interest charge recorded',
        detail:
            '${row['contact']} · ${row['number']} · ${_money(result.amount)}',
      );
      _notice('Interest charge ${result.number} recorded.');
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (error) {
      _notice(
        'Interest charge could not be recorded. No changes were saved. $error',
      );
    }
  }

  Future<void> _editLedgerInterestRule([Map? existingRule]) async {
    if (!_can('settings')) {
      _notice('Your account cannot manage interest rules.');
      return;
    }
    final accounts =
        chartOfAccounts(data).entries
            .where((entry) => {'Asset', 'Liability'}.contains(entry.value))
            .map((entry) => entry.key)
            .toList()
          ..sort();
    if (accounts.isEmpty) {
      _notice(
        'Add an Asset or Liability ledger to the chart of accounts first.',
      );
      return;
    }
    final initialDate = DateTime.now().toIso8601String().split('T').first;
    final selectedAccount = '${existingRule?['account'] ?? ''}';
    final initial = <String, String>{
      'account': accounts.contains(selectedAccount)
          ? selectedAccount
          : accounts.first,
      'enabled': existingRule?['enabled'] == false ? 'Disabled' : 'Enabled',
      'annualRate': '${existingRule?['annualRate'] ?? ''}',
      'ratePeriods': interestRatePeriodsText(existingRule?['ratePeriods']),
      'balanceType': '${existingRule?['balanceType'] ?? 'Either'}',
      'dayBasis': existingRule?['dayBasis'] == 360 ? '360 days' : '365 days',
      'startDate': '${existingRule?['startDate'] ?? initialDate}',
      'includeImportedHistory': existingRule?['includeImportedHistory'] == true
          ? 'Include imported'
          : 'Exclude imported',
      'compounding': existingRule?['compound'] == true ? 'Compound' : 'Simple',
    };
    final values = await _fieldsDialog(
      existingRule == null
          ? 'Add ledger interest rule'
          : 'Edit ledger interest rule',
      [
        ('account', 'Balance-sheet ledger'),
        ('enabled', 'Rule status'),
        ('annualRate', 'Annual interest rate (%)'),
        ('ratePeriods', 'Rate changes (YYYY-MM-DD=rate; ...)'),
        ('balanceType', 'Calculate on balance'),
        ('dayBasis', 'Day-count basis'),
        ('startDate', 'Start date (YYYY-MM-DD)'),
        ('includeImportedHistory', 'Imported history'),
        ('compounding', 'Posted interest treatment'),
      ],
      initial: initial,
      selectOptions: {
        'account': accounts,
        'enabled': ['Enabled', 'Disabled'],
        'balanceType': ['Debit', 'Credit', 'Either'],
        'dayBasis': ['365 days', '360 days'],
        'includeImportedHistory': ['Exclude imported', 'Include imported'],
        'compounding': ['Simple', 'Compound'],
      },
    );
    if (values == null) return;
    try {
      final id = '${existingRule?['id'] ?? _id()}';
      final draft = saveLedgerInterestRule(
        data,
        id: id,
        values: {
          'account': values['account'],
          'enabled': values['enabled'] == 'Enabled',
          'annualRate': _number(values['annualRate']),
          'ratePeriods': values['ratePeriods'],
          'balanceType': values['balanceType'],
          'dayBasis': values['dayBasis'] == '360 days' ? 360 : 365,
          'startDate': values['startDate'],
          'includeImportedHistory':
              values['includeImportedHistory'] == 'Include imported',
          'compound': values['compounding'] == 'Compound',
        },
      );
      await _commit(
        draft,
        action: existingRule == null
            ? 'Ledger interest rule added'
            : 'Ledger interest rule edited',
        detail:
            '${values['account']} · ${values['annualRate']}% · ${values['balanceType']}',
      );
      _notice('Ledger interest rule saved.');
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (error) {
      _notice(
        'Could not save the interest rule. No changes were saved. $error',
      );
    }
  }

  Future<void> _recordLedgerInterestCharge(Map row) async {
    if (!_can('settings')) {
      _notice('Your account cannot post ledger interest.');
      return;
    }
    final amount = _number(row['unpostedInterest']);
    if (!amount.isFinite || amount <= 0) {
      _notice('This ledger has no unposted interest.');
      return;
    }
    final approval = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Post ledger interest'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${row['account']} · ${_money(amount)}'),
              const SizedBox(height: 12),
              Text(
                row['historyComplete'] == true
                    ? 'This posts a balanced interest journal using the displayed account balance.'
                    : 'Some imported ledger history is excluded. This posts a balanced interest journal using the available history only.',
              ),
              const SizedBox(height: 8),
              const Text('Review the applicable tax treatment before posting.'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Post interest'),
          ),
        ],
      ),
    );
    if (approval != true) return;
    final id = _id();
    final number = 'INTL-${DateTime.now().millisecondsSinceEpoch}';
    try {
      final result = recordLedgerInterestCharge(
        data,
        ruleId: '${row['ruleId']}',
        createdAt: DateTime.now(),
        actor: '${currentUser['username'] ?? 'Owner'}',
        id: id,
        number: number,
      );
      await _commit(
        result.data,
        action: 'Ledger interest posted',
        detail: '${row['account']} · ${_money(result.amount)}',
      );
      _notice('Ledger interest ${result.number} posted.');
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (error) {
      _notice(
        'Ledger interest could not be posted. No changes were saved. $error',
      );
    }
  }

  Future<Map<String, String>?> _fieldsDialog(
    String title,
    List<(String, String)> fields, {
    bool selectType = false,
    Map? initial,
    String initialType = 'Customer',
    Set<String> obscureFields = const {},
    Map<String, List<String>> selectOptions = const {},
    Map<String, String? Function(String)> validators = const {},
    Map<String, String> Function(Map<String, String>)? validateValues,
  }) => showDialog<Map<String, String>>(
    context: context,
    builder: (_) => FieldsDialog(title: title, fields: fields, initial: initial,
      selectType: selectType, initialType: initialType,
      obscureFields: obscureFields, selectOptions: selectOptions,
      validators: validators, validateValues: validateValues),
  );

  void _showRecord(Map r, String label) {
    final items = (r['items'] as List?)?.cast<Map>() ?? [r];
    final salesReturns = label == 'Sale'
        ? (data['returns'] as List)
              .cast<Map>()
              .where(
                (record) =>
                    record['kind'] == 'sale' && record['originalId'] == r['id'],
              )
              .toList()
        : const <Map>[];
    final ewayBillDraft = label == 'Sale'
        ? (data['ewayBills'] as List)
              .cast<Map>()
              .where((draft) => draft['invoiceId'] == r['id'])
              .firstOrNull
        : null;
    final irnResponse = label == 'Sale'
        ? _irnResponseFor(r, collection: 'sales')
        : null;
    final itemText = items
        .map(
          (item) =>
              '${item['product']} × ${item['quantity'] ?? r['quantity']}  ·  HSN ${item['hsn'] ?? '—'}  ·  ${gstTreatment(item)} · ${item['taxType'] ?? 'Unclassified'} ${_money(_number(item['tax']))}',
        )
        .join('\n');
    final settlementText = r['legacyImported'] == true
        ? 'Source settled ${_money(_number(r['sourcePaid']))} · live balances unchanged'
        : 'Paid ${_money(_number(r['paid']))}';
    final sourceReference = r['sourceVoucherNumber'] == null
        ? ''
        : '\nTally source: ${r['sourceVoucherType'] ?? 'Voucher'} ${r['sourceVoucherNumber']}';
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${r['number']}'),
        content: Text(
          '$label for ${r['contact']}\n$itemText\nSubtotal ${_money(_number(r['subtotal']))} · Tax ${_money(_number(r['tax']))}\nCGST ${_money(_number(r['cgst']))} · SGST ${_money(_number(r['sgst']))} · IGST ${_money(_number(r['igst']))}\nTotal ${_money(_number(r['amount']))}\n$settlementText · ${r['status']}$sourceReference${ewayBillDraft == null ? '' : '\nE-Way Bill: ${ewayBillDraft['status']} · ${ewayBillDraft['fileName'] ?? ''}${ewayBillDraft['ewayBillNo'] == null ? '' : '\nE-Way Bill no.: ${ewayBillDraft['ewayBillNo']} · Valid until ${ewayBillDraft['validUpto'] ?? '—'}'}'}${irnResponse == null ? '' : '\nIRN: ${irnResponse['irn']} · Ack ${irnResponse['ackNumber']} · ${irnResponse['status']}'}',
        ),
        actions: [
          if (label == 'Sale' && r['legacyImported'] != true)
            if (salesReturns.isNotEmpty)
              TextButton.icon(
                onPressed: () async {
                  Navigator.pop(ctx);
                  await _showSalesReturns(r);
                },
                icon: const Icon(Icons.assignment_return_outlined),
                label: Text('Credit notes (${salesReturns.length})'),
              ),
          if (label == 'Sale' && r['legacyImported'] != true)
            if (irnResponse == null && _can('sales') && _can('import'))
              TextButton.icon(
                onPressed: () async {
                  Navigator.pop(ctx);
                  await _importIrpResponse(
                    r,
                    collection: 'sales',
                    documentType: 'INV',
                  );
                },
                icon: const Icon(Icons.download_done_outlined),
                label: const Text('Import IRP response'),
              )
            else if (irnResponse != null)
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _showIrnResponse(irnResponse);
                },
                icon: const Icon(Icons.verified_outlined),
                label: Text('IRN ${irnResponse['status']}'),
              ),
          if (label == 'Sale' && r['legacyImported'] != true)
            TextButton.icon(
              onPressed: () async {
                Navigator.pop(ctx);
                await _exportIrpInvoiceJson(r);
              },
              icon: const Icon(Icons.cloud_upload_outlined),
              label: const Text('Prepare IRP JSON'),
            ),
          if (label == 'Sale' && r['legacyImported'] != true)
            TextButton.icon(
              onPressed: () async {
                Navigator.pop(ctx);
                await _prepareEWayBillJson(r);
              },
              icon: const Icon(Icons.local_shipping_outlined),
              label: const Text('Prepare e-way bill'),
            ),
          if (label == 'Sale' &&
              ewayBillDraft != null &&
              ewayBillDraft['ewayBillNo'] == null &&
              _can('sales') &&
              _can('import'))
            TextButton.icon(
              onPressed: () async {
                Navigator.pop(ctx);
                await _importIssuedEWayBillResponse(r, ewayBillDraft);
              },
              icon: const Icon(Icons.assignment_turned_in_outlined),
              label: const Text('Import issued E-Way Bill response'),
            ),
          TextButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              await _exportRecordPdf(r, label);
            },
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('Export PDF'),
          ),
          TextButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              await _printRecord(r, label, thermal: false);
            },
            icon: const Icon(Icons.print_outlined),
            label: const Text('Print A4'),
          ),
          TextButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              await _printRecord(r, label, thermal: true);
            },
            icon: const Icon(Icons.receipt_outlined),
            label: Text(_thermalPrintLabel(data)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Map<String, dynamic> _invoiceContact(Map document) {
    final found = (data['contacts'] as List)
        .cast<Map>()
        .where((c) => c['id'] == document['contactId'])
        .firstOrNull;
    return Map<String, dynamic>.from(found ?? {'name': document['contact']});
  }

  Map<String, dynamic>? _irnResponseFor(
    Map document, {
    required String collection,
  }) => (data['irnResponses'] as List? ?? const [])
      .whereType<Map>()
      .where(
        (response) =>
            response['documentCollection'] == collection &&
            response['documentId'] == document['id'],
      )
      .toList()
      .firstOrNull
      ?.cast<String, dynamic>();

  void _showIrnResponse(Map response) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('IRP response · ${response['status']}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('IRN', style: TextStyle(fontWeight: FontWeight.w700)),
              SelectableText('${response['irn']}'),
              const SizedBox(height: 10),
              Text('Acknowledgement number: ${response['ackNumber']}'),
              Text('Acknowledgement date: ${response['ackDate']}'),
              const SizedBox(height: 10),
              const Text(
                'Signed data was imported and its IRN was matched to this document. Aangan does not verify IRP signatures locally; verify the signed QR or invoice through GSTN/IRP tools.',
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  Future<void> _importIrpResponse(
    Map document, {
    required String collection,
    required String documentType,
  }) async {
    if (!_can('sales') || !_can('import')) {
      _notice('Your account cannot import an IRP response.');
      return;
    }
    if (_irnResponseFor(document, collection: collection) != null) {
      _notice('An IRP response is already saved for this document.');
      return;
    }
    final selected = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'IRP response JSON', extensions: ['json']),
      ],
    );
    if (selected == null) return;
    try {
      if (await selected.length() > 5 * 1024 * 1024) {
        throw const FormatException('Choose an IRP response file under 5 MB.');
      }
      final date = DateTime.tryParse('${document['date'] ?? ''}');
      if (date == null) {
        throw const FormatException('The saved invoice date is invalid.');
      }
      final business = data['business'] as Map? ?? const {};
      final supplierGstin =
          '${document['businessGstin'] ?? business['gstin'] ?? ''}';
      final parsed = parseIrpResponse(
        source: await selected.readAsString(),
        supplierGstin: supplierGstin,
        documentType: documentType,
        documentNumber: '${document['number'] ?? ''}',
        documentDate: date,
      );
      final draft = _draft();
      (draft['irnResponses'] as List).insert(0, {
        'id': _id(),
        'documentCollection': collection,
        'documentId': document['id'],
        'documentNumber': document['number'],
        'documentType': documentType,
        'supplierGstin': supplierGstin,
        ...parsed,
        'sourceFileName': File(selected.path).uri.pathSegments.last,
        'importedAt': DateTime.now().toIso8601String(),
        'importedBy': currentUser['username'] ?? 'Owner',
        'signatureVerifiedLocally': false,
      });
      await _commit(
        draft,
        action: 'IRP response imported',
        detail: '$documentType ${document['number']} · IRN ${parsed['irn']}',
      );
      _notice(
        'IRP response saved. The IRN matches this document; verify the signed QR/signature through GSTN or IRP tools.',
      );
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (error) {
      _notice('Could not import the IRP response. $error');
    }
  }

  Future<Uint8List> _invoiceBytes(
    Map document,
    String label, {
    bool thermal = false,
    double thermalWidthMm = 80,
    double thermalMarginMm = 4,
  }) {
    final response = _irnResponseFor(
      document,
      collection: label == 'Credit note' ? 'returns' : 'sales',
    );
    final printableDocument = Map<String, dynamic>.from(document);
    if (response != null) printableDocument['irnResponse'] = response;
    if (label == 'Sale') {
      final ewayBill = (data['ewayBills'] as List? ?? const [])
          .whereType<Map>()
          .where((record) => record['invoiceId'] == document['id'])
          .firstOrNull;
      if (ewayBill?['ewayBillNo'] != null) {
        printableDocument['ewayBillDetails'] = ewayBill;
      }
    }
    return const InvoicePdf().build(
      business: Map<String, dynamic>.from(data['business'] as Map? ?? {}),
      document: printableDocument,
      contact: _invoiceContact(document),
      documentKind: label,
      currency: activeCurrency,
      thermal: thermal,
      thermalWidthMm: thermalWidthMm,
      thermalMarginMm: thermalMarginMm,
    );
  }

  Future<void> _exportRecordPdf(Map document, String label) async {
    try {
      final location = await getSaveLocation(
        suggestedName: '${document['number'] ?? 'invoice'}.pdf',
        acceptedTypeGroups: const [
          XTypeGroup(label: 'PDF document', extensions: ['pdf']),
        ],
      );
      if (location == null) return;
      if (!await _allowPortableOutput(location.path)) return;
      final bytes = await _invoiceBytes(document, label);
      await File(location.path).writeAsBytes(bytes, flush: true);
      _notice('PDF saved to ${location.path}');
    } catch (error) {
      _notice('Could not export the PDF. $error');
    }
  }

  Map<String, dynamic>? _currentQuotation(Map quote) {
    if (!_can('sales') || !_can('export')) {
      _notice('Your account cannot export quotations.');
      return null;
    }
    for (final item in data['quotations'] as List? ?? const []) {
      if (item is Map && item['id'] == quote['id']) {
        return Map<String, dynamic>.from(item);
      }
    }
    _notice('Quotation is no longer available.');
    return null;
  }

  Future<Uint8List> _quotationPdfBytes(Map<String, dynamic> quote) =>
      const QuotationPdf().build(
        business: Map<String, dynamic>.from(data['business'] as Map),
        quotation: quote,
      );

  Future<(String, Map<String, dynamic>)?> _saveQuotationPdf(Map<String, dynamic> quote) async {
    final current = _currentQuotation(quote);
    if (current == null) return null;
    try {
      final location = await getSaveLocation(
        suggestedName: '${current['number'] ?? 'quotation'}.pdf',
        acceptedTypeGroups: const [XTypeGroup(label: 'PDF document', extensions: ['pdf'])],
      );
      if (location == null || !_can('export')) return null;
      if (!await _allowPortableOutput(location.path)) return null;
      final latest = _currentQuotation(current);
      if (latest == null) return null;
      await File(location.path).writeAsBytes(await _quotationPdfBytes(latest), flush: true);
      return (location.path, latest);
    } catch (error) {
      _notice('Could not export the quotation PDF. $error');
      return null;
    }
  }

  Future<void> _exportQuotationPdf(Map<String, dynamic> quote) async {
    final saved = await _saveQuotationPdf(quote);
    if (saved != null) _notice('Quotation PDF saved to ${saved.$1}');
  }

  Future<void> _exportProformaPdf(Map<String, dynamic> document) async {
    if (!ready || workspace == null || !_can('sales') || !_can('export')) {
      _notice('Your account cannot export proforma invoices.');
      return;
    }
    try {
      final location = await getSaveLocation(
        suggestedName: '${document['number'] ?? 'proforma'}.pdf',
        acceptedTypeGroups: const [XTypeGroup(label: 'PDF document', extensions: ['pdf'])],
      );
      if (location == null || !ready || workspace == null || !_can('sales') || !_can('export')) return;
      if (!await _allowPortableOutput(location.path)) return;
      if (!ready || workspace == null || !_can('sales') || !_can('export')) return;
      final matches = (data['proformas'] as List? ?? const [])
          .whereType<Map>()
          .where((row) => row['id'] == document['id'])
          .toList();
      if (matches.length != 1) throw const FormatException('Proforma is no longer available.');
      final bytes = await const QuotationPdf().build(
        business: Map<String, dynamic>.from(data['business'] as Map),
        quotation: Map<String, dynamic>.from(matches.single),
        proforma: true,
      );
      if (!ready || workspace == null || !_can('sales') || !_can('export')) return;
      await File(location.path).writeAsBytes(bytes, flush: true);
      _notice('Proforma PDF saved to ${location.path}');
    } catch (error) {
      _notice('Could not export the proforma PDF. $error');
    }
  }

  Future<void> _shareQuotationWhatsApp(Map<String, dynamic> quote) async {
    final current = _currentQuotation(quote);
    if (current == null) return;
    try {
      quotationWhatsAppLink(current);
    } catch (error) {
      _notice('Could not prepare the WhatsApp message. $error');
      return;
    }
    final saved = await _saveQuotationPdf(current);
    if (saved == null) return;
    final path = saved.$1;
    final link = quotationWhatsAppLink(saved.$2);
    if (!Platform.isWindows) {
      _notice('PDF saved to $path. Open WhatsApp manually, choose the recipient, attach this PDF, and press Send. Delivery is not verified.');
      return;
    }
    try {
      await Process.start('explorer.exe', [link.toString()], mode: ProcessStartMode.detached);
      _notice('PDF saved to $path. WhatsApp opening was requested. Choose the recipient, attach the PDF, and press Send. Delivery is not verified.');
    } catch (error) {
      _notice('PDF saved to $path, but WhatsApp could not open. Open WhatsApp manually, attach the PDF, and press Send. $error');
    }
  }

  Future<void> _printQuotationPdf(Map<String, dynamic> quote) async {
    final current = _currentQuotation(quote);
    if (current == null) return;
    try {
      await Printing.layoutPdf(
        name: '${current['number'] ?? 'Quotation'}',
        format: PdfPageFormat.a4,
        onLayout: (_) => _quotationPdfBytes(current),
      );
    } catch (error) {
      _notice('Could not open the quotation print dialog. $error');
    }
  }

  Future<void> _exportIrpInvoiceJson(Map invoice) async {
    if (!_can('export')) {
      _notice('Your account cannot export invoice data.');
      return;
    }
    try {
      final business = Map<String, dynamic>.from(data['business'] as Map);
      final buyer = _invoiceContact(invoice);
      final payload = buildIrpInvoicePayload(
        business: business,
        invoice: Map<String, dynamic>.from(invoice),
        buyer: buyer,
        existingDocuments: <Map>[
          ...(data['sales'] as List).cast<Map>(),
          ...(data['returns'] as List).cast<Map>().where(
            (record) => record['kind'] == 'sale',
          ),
        ],
      );
      final location = await getSaveLocation(
        suggestedName: '${invoice['number'] ?? 'invoice'}-irp.json',
        acceptedTypeGroups: const [
          XTypeGroup(label: 'JSON request', extensions: ['json']),
        ],
      );
      if (location == null) return;
      if (!await _allowPortableOutput(location.path)) return;
      await File(location.path).writeAsString(
        const JsonEncoder.withIndent('  ').convert(payload),
        flush: true,
      );
      _notice(
        'IRP request JSON prepared. Review it and submit it through an authorized Invoice Registration Portal to receive an IRN.',
      );
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (error) {
      _notice('Could not prepare IRP JSON. $error');
    }
  }

  Future<void> _showSalesReturns(Map sale) => showDialog<void>(
    context: context,
    builder: (ctx) {
      final notes = (data['returns'] as List)
          .cast<Map>()
          .where(
            (record) =>
                record['kind'] == 'sale' && record['originalId'] == sale['id'],
          )
          .toList();
      return AlertDialog(
        title: Text('Credit notes for ${sale['number']}'),
        content: SizedBox(
          width: 440,
          child: ListView(
            shrinkWrap: true,
            children: notes
                .map(
                  (note) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${note['number']} · ${_money(_number(note['amount']))}',
                    ),
                    subtitle: Text(
                      '${note['date'] ?? ''}\n${(note['items'] as List? ?? const []).length} returned item(s)',
                    ),
                    trailing: PopupMenuButton<String>(
                      tooltip: 'Credit note actions',
                      onSelected: (action) async {
                        Navigator.pop(ctx);
                        switch (action) {
                          case 'pdf':
                            await _exportRecordPdf(note, 'Credit note');
                          case 'a4':
                            await _printRecord(
                              note,
                              'Credit note',
                              thermal: false,
                            );
                          case 'thermal':
                            await _printRecord(
                              note,
                              'Credit note',
                              thermal: true,
                            );
                          case 'irp':
                            await _exportIrpCreditNoteJson(note);
                          case 'importResponse':
                            await _importIrpResponse(
                              note,
                              collection: 'returns',
                              documentType: 'CRN',
                            );
                          case 'viewResponse':
                            final response = _irnResponseFor(
                              note,
                              collection: 'returns',
                            );
                            if (response != null) _showIrnResponse(response);
                        }
                      },
                      itemBuilder: (_) => [
                        if (_can('export'))
                          const PopupMenuItem(
                            value: 'pdf',
                            child: Text('Save credit note PDF'),
                          ),
                        const PopupMenuItem(
                          value: 'a4',
                          child: Text('Print A4'),
                        ),
                        PopupMenuItem(
                          value: 'thermal',
                          child: Text(_thermalPrintLabel(data)),
                        ),
                        if (_can('export'))
                          const PopupMenuItem(
                            value: 'irp',
                            child: Text('Prepare IRP JSON'),
                          ),
                        if (_can('sales') &&
                            _can('import') &&
                            _irnResponseFor(note, collection: 'returns') ==
                                null)
                          const PopupMenuItem(
                            value: 'importResponse',
                            child: Text('Import IRP response'),
                          ),
                        if (_irnResponseFor(note, collection: 'returns') !=
                            null)
                          const PopupMenuItem(
                            value: 'viewResponse',
                            child: Text('View imported IRP response'),
                          ),
                      ],
                    ),
                  ),
                )
                .toList(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );

  void _openReturnedDocument(Map returned) {
    final isSaleReturn = returned['kind'] == 'sale';
    final originalCollection = isSaleReturn ? 'sales' : 'purchases';
    final original = (data[originalCollection] as List)
        .cast<Map>()
        .where((record) => record['id'] == returned['originalId'])
        .firstOrNull;
    if (original == null) {
      _notice('The original transaction for this return was not found.');
      return;
    }
    if (isSaleReturn) {
      _showSalesReturns(original);
    } else {
      _showPurchaseReturns(original);
    }
  }

  Future<void> _showPurchaseReturns(Map purchase) => showDialog<void>(
    context: context,
    builder: (ctx) {
      final notes = (data['returns'] as List)
          .cast<Map>()
          .where(
            (record) =>
                record['kind'] == 'purchase' &&
                record['originalId'] == purchase['id'],
          )
          .toList();
      return AlertDialog(
        title: Text('Debit notes for ${purchase['number']}'),
        content: SizedBox(
          width: 440,
          child: ListView(
            shrinkWrap: true,
            children: notes
                .map(
                  (note) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${note['number']} · ${_money(_number(note['amount']))}',
                    ),
                    subtitle: Text(
                      '${note['date'] ?? ''}\n${(note['items'] as List? ?? const []).length} returned item(s)',
                    ),
                    trailing: PopupMenuButton<String>(
                      tooltip: 'Debit note actions',
                      onSelected: (action) async {
                        Navigator.pop(ctx);
                        switch (action) {
                          case 'pdf':
                            await _exportRecordPdf(note, 'Debit note');
                          case 'a4':
                            await _printRecord(
                              note,
                              'Debit note',
                              thermal: false,
                            );
                          case 'thermal':
                            await _printRecord(
                              note,
                              'Debit note',
                              thermal: true,
                            );
                        }
                      },
                      itemBuilder: (_) => [
                        if (_can('export'))
                          const PopupMenuItem(
                            value: 'pdf',
                            child: Text('Save debit note PDF'),
                          ),
                        const PopupMenuItem(
                          value: 'a4',
                          child: Text('Print A4'),
                        ),
                        PopupMenuItem(
                          value: 'thermal',
                          child: Text(_thermalPrintLabel(data)),
                        ),
                      ],
                    ),
                  ),
                )
                .toList(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );

  Future<void> _exportIrpCreditNoteJson(Map creditNote) async {
    if (!_can('export')) {
      _notice('Your account cannot export invoice data.');
      return;
    }
    try {
      final business = Map<String, dynamic>.from(data['business'] as Map);
      final buyer = _invoiceContact(creditNote);
      final payload = buildIrpInvoicePayload(
        business: business,
        invoice: Map<String, dynamic>.from(creditNote),
        buyer: buyer,
        existingDocuments: <Map>[
          ...(data['sales'] as List).cast<Map>(),
          ...(data['returns'] as List).cast<Map>().where(
            (record) => record['kind'] == 'sale',
          ),
        ],
        products: (data['products'] as List).cast<Map>(),
        documentType: 'CRN',
      );
      final location = await getSaveLocation(
        suggestedName: '${creditNote['number'] ?? 'credit-note'}-irp.json',
        acceptedTypeGroups: const [
          XTypeGroup(label: 'IRP credit note JSON', extensions: ['json']),
        ],
      );
      if (location == null) return;
      if (!await _allowPortableOutput(location.path)) return;
      await File(location.path).writeAsString(
        const JsonEncoder.withIndent('  ').convert(payload),
        flush: true,
      );
      _notice(
        'IRP credit-note JSON prepared. Review and submit it through an authorized Invoice Registration Portal to receive an IRN.',
      );
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (error) {
      _notice('Could not prepare IRP credit-note JSON. $error');
    }
  }

  Future<void> _prepareEWayBillJson(Map invoice) async {
    if (!_can('export')) {
      _notice('Your account cannot export invoice data.');
      return;
    }
    final alreadyIssued = (data['ewayBills'] as List? ?? const [])
        .whereType<Map>()
        .where((record) => record['invoiceId'] == invoice['id'])
        .any((record) => record['ewayBillNo'] != null);
    if (alreadyIssued) {
      _notice(
        'This invoice already has an issued E-Way Bill. Import its response instead of creating another draft.',
      );
      return;
    }
    final distance = TextEditingController(text: '0');
    final vehicleNumber = TextEditingController();
    final transporterId = TextEditingController();
    final transporterName = TextEditingController();
    final transportDocumentNumber = TextEditingController();
    final transportDocumentDate = TextEditingController(
      text: '${invoice['date'] ?? ''}'.split('T').first,
    );
    var mode = '1';
    var vehicleType = 'R';
    final transport = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('Transport details'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: mode,
                    decoration: const InputDecoration(
                      labelText: 'Transport mode',
                    ),
                    items: const [
                      DropdownMenuItem(value: '1', child: Text('Road')),
                      DropdownMenuItem(value: '2', child: Text('Rail')),
                      DropdownMenuItem(value: '3', child: Text('Air')),
                      DropdownMenuItem(value: '4', child: Text('Ship')),
                    ],
                    onChanged: (value) => refresh(() => mode = value ?? mode),
                  ),
                  TextField(
                    controller: distance,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Distance in km (0 lets GSTN calculate)',
                    ),
                  ),
                  if (mode == '1' || mode == '4') ...[
                    TextField(
                      controller: vehicleNumber,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'Vehicle number',
                      ),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: vehicleType,
                      decoration: const InputDecoration(
                        labelText: 'Vehicle type',
                      ),
                      items: const [
                        DropdownMenuItem(value: 'R', child: Text('Regular')),
                        DropdownMenuItem(
                          value: 'O',
                          child: Text('Over-dimensional cargo'),
                        ),
                      ],
                      onChanged: (value) =>
                          refresh(() => vehicleType = value ?? vehicleType),
                    ),
                  ],
                  if (mode != '1') ...[
                    TextField(
                      controller: transportDocumentNumber,
                      decoration: const InputDecoration(
                        labelText: 'Transport document number',
                      ),
                    ),
                    TextField(
                      controller: transportDocumentDate,
                      decoration: const InputDecoration(
                        labelText: 'Transport document date (YYYY-MM-DD)',
                      ),
                    ),
                  ],
                  TextField(
                    controller: transporterId,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Transporter GSTIN / ID (optional)',
                    ),
                  ),
                  TextField(
                    controller: transporterName,
                    decoration: const InputDecoration(
                      labelText: 'Transporter name (optional)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'This prepares an offline JSON draft only. Check GSTINs, PIN codes, HSN and transport data, then use the GSTN portal or an approved GSP to issue the bill. Some e-invoice cases must be generated through the IRP flow.',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, {
                'mode': mode,
                'distance': distance.text.trim(),
                'vehicleNumber': vehicleNumber.text.trim(),
                'vehicleType': vehicleType,
                'transporterId': transporterId.text.trim(),
                'transporterName': transporterName.text.trim(),
                'transportDocumentNumber': transportDocumentNumber.text.trim(),
                'transportDocumentDate': transportDocumentDate.text.trim(),
              }),
              child: const Text('Prepare draft JSON'),
            ),
          ],
        ),
      ),
    );
    distance.dispose();
    vehicleNumber.dispose();
    transporterId.dispose();
    transporterName.dispose();
    transportDocumentNumber.dispose();
    transportDocumentDate.dispose();
    if (transport == null || !mounted) return;
    try {
      final business = Map<String, dynamic>.from(data['business'] as Map);
      final buyer = _invoiceContact(invoice);
      final parsedTransportDate = transport['transportDocumentDate']!.isEmpty
          ? null
          : DateTime.tryParse(transport['transportDocumentDate']!);
      if (transport['transportDocumentDate']!.isNotEmpty &&
          parsedTransportDate == null) {
        throw const FormatException(
          'Transport document date must use YYYY-MM-DD format.',
        );
      }
      final payload = buildOutwardEWayBillDraft(
        business: business,
        invoice: Map<String, dynamic>.from(invoice),
        buyer: buyer,
        transportMode: transport['mode']!,
        distanceKm: transport['distance']!,
        vehicleNumber: transport['vehicleNumber']!,
        vehicleType: transport['vehicleType']!,
        transporterId: transport['transporterId']!,
        transporterName: transport['transporterName']!,
        transportDocumentNumber: transport['transportDocumentNumber']!,
        transportDocumentDate: parsedTransportDate,
      );
      final location = await getSaveLocation(
        suggestedName: '${invoice['number'] ?? 'invoice'}-ewaybill.json',
        acceptedTypeGroups: const [
          XTypeGroup(label: 'E-Way Bill JSON data draft', extensions: ['json']),
        ],
      );
      if (location == null) return;
      if (!await _allowPortableOutput(location.path)) return;
      await File(location.path).writeAsString(
        const JsonEncoder.withIndent('  ').convert(payload),
        flush: true,
      );
      final draft = _draft();
      final drafts = (draft['ewayBills'] as List).cast<Map>();
      final existing = drafts
          .where((item) => item['invoiceId'] == invoice['id'])
          .firstOrNull;
      final record = <String, dynamic>{
        'id': existing?['id'] ?? _id(),
        'invoiceId': invoice['id'],
        'invoiceNumber': invoice['number'],
        'date': invoice['date'],
        'status': 'Draft · not issued',
        'createdAt': DateTime.now().toIso8601String(),
        'createdBy': currentUser['username'] ?? 'Owner',
        'fileName': File(location.path).uri.pathSegments.last,
        'payload': payload,
      };
      drafts.removeWhere((item) => item['invoiceId'] == invoice['id']);
      drafts.insert(0, record);
      await _commit(
        draft,
        action: 'E-Way Bill draft prepared',
        detail: '${invoice['number']} · ${record['fileName']}',
      );
      _notice('Draft exported and saved. The E-Way Bill has not been issued.');
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (error) {
      _notice('Could not prepare the E-Way Bill draft. $error');
    }
  }

  Future<void> _importIssuedEWayBillResponse(
    Map invoice,
    Map selectedDraft,
  ) async {
    if (!_can('sales') || !_can('import')) {
      _notice('Your account cannot import an E-Way Bill response.');
      return;
    }
    if (selectedDraft['ewayBillNo'] != null) {
      _notice('An issued E-Way Bill is already attached to this invoice.');
      return;
    }
    final selected = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'GSTN E-Way Bill response JSON',
          extensions: ['json'],
        ),
      ],
    );
    if (selected == null) return;
    try {
      if (await selected.length() > 5 * 1024 * 1024) {
        throw const FormatException(
          'Choose an E-Way Bill response under 5 MB.',
        );
      }
      final payload = Map<String, dynamic>.from(
        (selectedDraft['payload'] as Map?) ?? const {},
      );
      final parsed = parseIssuedEWayBillResponse(
        source: await selected.readAsString(),
        draftPayload: payload,
      );
      final duplicate = (data['ewayBills'] as List? ?? const [])
          .whereType<Map>()
          .any(
            (record) =>
                record['id'] != selectedDraft['id'] &&
                '${record['ewayBillNo'] ?? ''}' == parsed['ewayBillNo'],
          );
      if (duplicate) {
        throw const FormatException(
          'This E-Way Bill number is already attached to another invoice.',
        );
      }
      final hasDocumentReference =
          parsed.containsKey('responseDocNo') ||
          parsed.containsKey('responseDocDate') ||
          parsed.containsKey('responseFromGstin');
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Attach issued E-Way Bill'),
          content: Text(
            'E-Way Bill ${parsed['ewayBillNo']}\nInvoice ${invoice['number']}\nIssued ${parsed['ewayBillDate']}\nValid until ${parsed['validUpto']}\n\n${hasDocumentReference ? 'The response includes a document reference that matches this draft.' : 'This response contains the E-Way Bill number and validity, but no invoice reference. Confirm it belongs to this invoice before attaching it.'}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Attach to invoice'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final draft = _draft();
      final current = (draft['ewayBills'] as List).cast<Map>().firstWhere(
        (record) => record['id'] == selectedDraft['id'],
      );
      if (current['ewayBillNo'] != null) {
        _notice('An issued E-Way Bill is already attached to this invoice.');
        return;
      }
      current.addAll({
        ...parsed,
        'status': 'Issued · response imported',
        'responseFileName': File(selected.path).uri.pathSegments.last,
        'responseImportedAt': DateTime.now().toIso8601String(),
        'responseImportedBy': currentUser['username'] ?? 'Owner',
        'responseDocumentReferenceMatched': hasDocumentReference,
      });
      await _commit(
        draft,
        action: 'Issued E-Way Bill response imported',
        detail: '${invoice['number']} · EWB ${parsed['ewayBillNo']}',
      );
      if (!mounted) return;
      _notice(
        'Issued E-Way Bill ${parsed['ewayBillNo']} was attached and synced.',
      );
    } on FormatException catch (error) {
      if (!mounted) return;
      _notice(error.message);
    } catch (error) {
      if (!mounted) return;
      _notice('Could not import the E-Way Bill response. $error');
    }
  }

  Future<void> _printRecord(
    Map document,
    String label, {
    required bool thermal,
  }) async {
    try {
      final printerSetting = ((data['settings'] as Map?)?['printer'] as Map?)
          ?.cast<String, dynamic>();
      final printerUrl = '${printerSetting?['url'] ?? ''}';
      final configuredWidth =
          double.tryParse('${printerSetting?['receiptWidthMm'] ?? 80}') ?? 80;
      final receiptWidthMm = configuredWidth == 58 ? 58.0 : 80.0;
      final configuredMargin =
          double.tryParse('${printerSetting?['thermalMarginMm'] ?? 4}') ?? 4;
      final thermalMarginMm = configuredMargin.clamp(0, 8).toDouble();
      final format = thermal
          ? thermalInvoicePageFormat(
              widthMm: receiptWidthMm,
              marginMm: thermalMarginMm,
            )
          : PdfPageFormat.a4;
      Future<Uint8List> layout(_) => _invoiceBytes(
        document,
        label,
        thermal: thermal,
        thermalWidthMm: receiptWidthMm,
        thermalMarginMm: thermalMarginMm,
      );
      final documentName = '${document['number'] ?? 'invoice'}';
      if (printerUrl.isNotEmpty) {
        final printers = await Printing.listPrinters();
        final selectedPrinter = printers
            .where(
              (printer) => printer.url == printerUrl && printer.isAvailable,
            )
            .firstOrNull;
        if (selectedPrinter != null) {
          await Printing.directPrintPdf(
            printer: selectedPrinter,
            name: documentName,
            format: format,
            usePrinterSettings: printerSetting?['useDriverSettings'] == true,
            onLayout: layout,
          );
          return;
        }
        _notice('Saved printer is unavailable. Choose another printer.');
      }
      await Printing.layoutPdf(
        name: documentName,
        format: format,
        onLayout: layout,
      );
    } catch (error) {
      _notice('Could not open the printer dialog. $error');
    }
  }

  Future<void> _showAudit() async => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Recent changes'),
      content: SizedBox(
        width: 450,
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: (data['audit'] as List).length,
          itemBuilder: (context, index) {
            final entry = (data['audit'] as List)[index] as Map;
            return ListTile(
              dense: true,
              title: Text('${entry['action'] ?? 'Change'}'),
              subtitle: Text(
                '${entry['detail'] ?? ''}${entry['changes'] is List && (entry['changes'] as List).isNotEmpty ? '\nChanged: ${(entry['changes'] as List).join(', ')}' : ''}\n${entry['at'] ?? ''} · ${entry['user'] ?? 'Owner'}',
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Close'),
        ),
      ],
    ),
  );
  Future<void> _backup() async {
    if (!_can('backup')) {
      _notice('Your account cannot create backups.');
      return;
    }
    final path = await getDirectoryPath(
      confirmButtonText: 'Choose backup folder',
    );
    if (path == null || path.isEmpty) return;
    if (!await _allowPortableOutput(path, isDirectory: true)) return;
    try {
      final dest = Directory(path);
      await dest.create(recursive: true);
      final backup = File(
        '${dest.path}${Platform.pathSeparator}business-${DateTime.now().toUtc().microsecondsSinceEpoch}.enc',
      );
      await workspace!.exportBackup(backup);
      _notice('Encrypted backup verified and saved to ${backup.path}.');
    } catch (error) {
      _notice(
        'Could not create the encrypted backup. Check the drive and available space. $error',
      );
    }
  }

  /// Portable mode may write a manual backup to another external volume, but
  /// never to the volume that contains this PC's app data. Resolving the
  /// destination ancestor prevents a junction or symlink from redirecting a
  /// write back to the host.
  Future<bool> _allowPortableOutput(
    String path, {
    bool isDirectory = false,
  }) async {
    if (workspace?.salt == null) return true;
    try {
      final hostAppData = await getApplicationSupportDirectory();
      if (await isOnDifferentResolvedVolume(
        hostAppData,
        path,
        destinationIsDirectory: isDirectory,
      )) {
        return true;
      }
    } catch (_) {
      // Fail closed when the destination cannot be resolved safely.
    }
    _notice(
      'Portable mode can only save business files to a drive separate from this PC’s app-data drive. Choose another external drive.',
    );
    return false;
  }

  Future<void> _configureAutomaticBackup() async {
    if (!_can('backup')) {
      _notice('Your account cannot change automatic backup settings.');
      return;
    }
    final settings = data['settings'] as Map? ?? const {};
    final destination = TextEditingController(
      text: '${settings['automaticBackupPath'] ?? ''}',
    );
    final path = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Automatic encrypted backup'),
        content: TextField(
          controller: destination,
          decoration: InputDecoration(
            labelText: workspace?.salt != null
                ? 'Backup folder on the workspace drive'
                : 'Backup folder on this or another drive',
            hintText: workspace?.salt != null
                ? '${workspace!.directory.path}\\backups'
                : r'E:\Aangan automatic backups',
            suffixIcon: IconButton(
              tooltip: 'Browse for backup folder',
              onPressed: () async {
                final selected = await getDirectoryPath(
                  initialDirectory: destination.text.trim().isEmpty
                      ? null
                      : destination.text.trim(),
                  confirmButtonText: 'Choose backup folder',
                );
                if (selected != null) destination.text = selected;
              },
              icon: const Icon(Icons.folder_open_outlined),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ''),
            child: const Text('Turn off'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, destination.text.trim()),
            child: const Text('Save and back up now'),
          ),
        ],
      ),
    );
    if (path == null) return;
    var backupPath = '';
    if (path.isNotEmpty) {
      backupPath = Directory(path).absolute.path;
      if (!await _allowPortableOutput(backupPath, isDirectory: true)) return;
      if (workspace?.salt != null &&
          !await isOnSameResolvedVolume(
            workspace!.directory,
            backupPath,
            destinationIsDirectory: true,
          )) {
        _notice(
          'Portable automatic backups must be on the same external drive as this workspace.',
        );
        return;
      }
      try {
        final directory = Directory(backupPath);
        await directory.create(recursive: true);
        final probe = File(
          '${directory.path}${Platform.pathSeparator}.aangan-backup-check-${DateTime.now().microsecondsSinceEpoch}.tmp',
        );
        try {
          await probe.writeAsBytes(const <int>[], flush: true);
        } finally {
          if (await probe.exists()) await probe.delete();
        }
      } catch (error) {
        _notice(
          'This backup folder is not writable. Choose a connected drive and try again. $error',
        );
        return;
      }
    }
    final draft = _draft();
    final updatedSettings = Map<String, dynamic>.from(
      (draft['settings'] as Map? ?? const {}).cast<String, dynamic>(),
    );
    updatedSettings['automaticBackupPath'] = backupPath;
    draft['settings'] = updatedSettings;
    await _commit(
      draft,
      action: backupPath.isEmpty
          ? 'Automatic backup disabled'
          : 'Automatic backup destination updated',
      detail: backupPath,
    );
    if (!mounted) return;
    if (backupPath.isEmpty) {
      _notice('Automatic backups are turned off.');
    } else if (workspace?.automaticBackupError != null) {
      _notice(
        'Workspace saved, but the automatic backup failed. Check the drive and folder path.',
      );
    } else {
      _notice(
        'Encrypted automatic backup enabled and checked; the five newest versions are kept.',
      );
    }
  }

  Future<void> _configureAutoLock() async {
    if (!_can('settings')) {
      _notice('Your account cannot change security settings.');
      return;
    }
    final settings = data['settings'] as Map? ?? const {};
    final current = int.tryParse('${settings['autoLockMinutes'] ?? 10}') ?? 10;
    final selected = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Automatic workspace lock'),
        content: DropdownButtonFormField<int>(
          initialValue: [1, 5, 10, 15, 30, 60].contains(current) ? current : 10,
          decoration: const InputDecoration(labelText: 'Lock after inactivity'),
          items: [1, 5, 10, 15, 30, 60]
              .map(
                (minutes) => DropdownMenuItem(
                  value: minutes,
                  child: Text('$minutes minutes'),
                ),
              )
              .toList(),
          onChanged: (value) => Navigator.pop(ctx, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (selected == null || !mounted) return;
    final draft = _draft();
    final updatedSettings = Map<String, dynamic>.from(
      draft['settings'] as Map? ?? const {},
    )..['autoLockMinutes'] = selected;
    draft['settings'] = updatedSettings;
    await _commit(
      draft,
      action: 'Workspace auto-lock updated',
      detail: 'Automatic lock after $selected minutes of inactivity',
    );
    _resetLockTimer();
    _notice('Workspace will lock after $selected minutes of inactivity.');
  }

  Future<void> _restoreBackup() async {
    if (!_can('backup')) {
      _notice('Your account cannot restore backups.');
      return;
    }
    final selected = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Encrypted Aangan backup', extensions: ['enc']),
      ],
    );
    if (selected == null || !mounted) return;
    final username = TextEditingController(
      text: '${currentUser['username'] ?? ''}',
    );
    final password = TextEditingController();
    final credentials = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm restore'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'This will replace the current workspace with ${selected.name}. After your credentials are verified, an encrypted safety copy of the current workspace will be saved beside it.',
              ),
              const SizedBox(height: 14),
              TextField(
                controller: username,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Username in this backup',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: password,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password for that account',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, {
              'username': username.text.trim(),
              'password': password.text,
            }),
            child: const Text('Verify and restore'),
          ),
        ],
      ),
    );
    username.dispose();
    password.dispose();
    if (credentials == null || !mounted) return;
    String? safetyCopyPath;
    var restoredWorkspaceSaved = false;
    try {
      final restored = _normalize(
        await workspace!.readBackup(File(selected.path)),
      );
      final restoredUser = (restored['users'] as List)
          .cast<Map>()
          .where(
            (user) =>
                usernameKey('${user['username']}') ==
                usernameKey(credentials['username'] ?? ''),
          )
          .firstOrNull;
      if (restoredUser == null ||
          !verifyUserPassword(
            credentials['password'] ?? '',
            '${restoredUser['salt'] ?? ''}',
            '${restoredUser['passwordHash'] ?? ''}',
            iterations: userPasswordIterations(
              restoredUser['passwordIterations'],
            ),
          )) {
        throw const FormatException(
          'Username or password does not match a user in that backup. No data was changed.',
        );
      }
      final changes = summarizeAuditChanges(data, restored);
      (restored['audit'] as List).insert(0, {
        'action': 'Backup restored',
        'detail': selected.name,
        'changes': changes,
        'at': DateTime.now().toIso8601String(),
        'user': restoredUser['username'],
      });
      final safetyCopy = File(
        '${workspace!.directory.path}${Platform.pathSeparator}business-before-restore-${DateTime.now().toUtc().microsecondsSinceEpoch}.enc',
      );
      await workspace!.exportBackup(safetyCopy);
      safetyCopyPath = safetyCopy.path;
      await workspace!.save(restored);
      restoredWorkspaceSaved = true;
      data = restored;
      businessName =
          (data['business'] as Map?)?['name']?.toString() ?? 'Your business';
      await _unlockWithUser(Map<String, dynamic>.from(restoredUser));
      _notice(
        'Backup restored. Your previous workspace is saved at $safetyCopyPath.',
      );
    } on FormatException catch (e) {
      _notice(e.message);
    } catch (e) {
      _notice(
        restoredWorkspaceSaved
            ? 'The backup was saved, but the app could not finish reopening it. Restart Aangan and sign in again. Your previous workspace copy is at $safetyCopyPath.'
            : 'Could not restore this backup. The current workspace was not replaced. ${safetyCopyPath == null ? '' : 'Safety copy: $safetyCopyPath · '}$e',
      );
    }
  }

  Future<void> _showStockHistory([Map? product]) async {
    final movements = (data['stockMovements'] as List)
        .where((m) => product == null || m['productId'] == product['id'])
        .toList();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          product == null
              ? 'Stock movement history'
              : '${product['name']} history',
        ),
        content: SizedBox(
          width: 680,
          child: movements.isEmpty
              ? const Text(
                  'Stock changes will appear here as you record opening stock, sales, purchases, and returns.',
                )
              : SingleChildScrollView(
                  child: _TableCard(
                    headers: const [
                      'Date',
                      'Product',
                      'Change',
                      'Before',
                      'After',
                      'Reference',
                    ],
                    rows: movements
                        .map<List<String>>(
                          (m) => [
                            _date(m['date']),
                            '${m['product']}',
                            '${m['type']} ${m['quantity']}',
                            '${m['before']}',
                            '${m['after']}',
                            '${m['reference']}',
                          ],
                        )
                        .toList(),
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _importCsv({String initialType = 'Products'}) async {
    if (!_can('import')) {
      _notice('Your account cannot import files.');
      return;
    }
    final path = TextEditingController();
    String type = initialType;
    final request = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('Import a spreadsheet'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Import products, people, CSV/Excel transaction history, Tally vouchers, or GSTN purchase statements. Historical transactions are archived without changing today’s stock, balances, or accounting.',
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'Import as'),
                  items:
                      const [
                            'Products',
                            'Customers',
                            'Suppliers',
                            'CSV/Excel sales history',
                            'CSV/Excel purchase history',
                            'CSV/Excel receipts history',
                            'CSV/Excel payments history',
                            'CSV/Excel journals history',
                            'GSTR-2A purchase matching',
                            'GSTR-2B purchase matching',
                            'Tally sales history',
                            'Tally purchase history',
                            'Tally receipts history',
                            'Tally payments history',
                            'Tally journals history',
                            'Tally credit note history',
                            'Tally debit note history',
                            'Tally physical stock history',
                            'Tally stock journal history',
                            'Tally other voucher history',
                          ]
                          .map(
                            (v) => DropdownMenuItem(value: v, child: Text(v)),
                          )
                          .toList(),
                  onChanged: (v) => refresh(() => type = v!),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: path,
                  decoration: const InputDecoration(
                    labelText: 'Spreadsheet file',
                    hintText: r'C:\Exports\products.xlsx',
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () async {
                      final files = await openFiles(
                        acceptedTypeGroups: [
                          XTypeGroup(
                            label: type.startsWith('CSV/Excel ')
                                ? 'Excel or CSV transaction history'
                                : 'Excel, CSV, or Tally XML',
                            extensions: type.startsWith('CSV/Excel ')
                                ? ['xlsx', 'xls', 'csv']
                                : ['xlsx', 'xls', 'csv', 'xml'],
                          ),
                        ],
                      );
                      if (files.isNotEmpty) {
                        path.text = files.first.path;
                        refresh(() {});
                      }
                    },
                    icon: const Icon(Icons.folder_open_outlined),
                    label: const Text('Browse'),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            if (!type.startsWith('GSTR') && !type.startsWith('CSV/Excel '))
              OutlinedButton.icon(
                onPressed: () =>
                    Navigator.pop(ctx, {'type': type, 'liveTally': 'true'}),
                icon: const Icon(Icons.sync_alt_outlined),
                label: const Text('Connect to Tally'),
              ),
            if (!type.startsWith('GSTR') && !type.startsWith('CSV/Excel '))
              OutlinedButton.icon(
                onPressed: () =>
                    Navigator.pop(ctx, {'type': type, 'tallyOdbc': 'true'}),
                icon: const Icon(Icons.storage_outlined),
                label: const Text('Connect using ODBC'),
              ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(ctx, {'type': type, 'path': path.text.trim()}),
              child: const Text('Import selected file'),
            ),
          ],
        ),
      ),
    );
    if (request == null) return;
    if (request['liveTally'] == 'true') {
      await _connectTallyAndImport(request['type']!);
      return;
    }
    if (request['tallyOdbc'] == 'true') {
      await _connectTallyOdbcAndImport(request['type']!);
      return;
    }
    if ((request['path'] ?? '').isEmpty) return;
    await _importSpreadsheet(request['path']!, request['type']!);
  }

  Future<void> _connectTallyAndImport(String type) async {
    if (!_can('import')) {
      _notice('Your account cannot import from Tally.');
      return;
    }
    final host = TextEditingController(text: '127.0.0.1');
    final port = TextEditingController(text: '9000');
    final company = TextEditingController();
    final defaultStart = accountingYearStart(data['business'] as Map?);
    final today = DateTime.now();
    final from = TextEditingController(
      text:
          '${defaultStart.year.toString().padLeft(4, '0')}-${defaultStart.month.toString().padLeft(2, '0')}-${defaultStart.day.toString().padLeft(2, '0')}',
    );
    final through = TextEditingController(
      text:
          '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}',
    );
    final includeVoucherDates = type.startsWith('Tally ');
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Connect to Tally'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Keep TallyPrime open with its HTTP server enabled. This connection only reads data from your selected company. Tally XML over HTTP is unencrypted, so use localhost or a trusted private network only.',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: host,
                  decoration: const InputDecoration(
                    labelText: 'Tally computer IP',
                    hintText: '127.0.0.1 or a private network IP',
                  ),
                ),
                TextField(
                  controller: port,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'HTTP port'),
                ),
                TextField(
                  controller: company,
                  decoration: const InputDecoration(
                    labelText: 'Company name as shown in Tally',
                  ),
                ),
                if (includeVoucherDates) ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: from,
                    decoration: const InputDecoration(
                      labelText: 'Voucher history from (YYYY-MM-DD)',
                    ),
                  ),
                  TextField(
                    controller: through,
                    decoration: const InputDecoration(
                      labelText: 'Voucher history through (YYYY-MM-DD)',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, {
              'host': host.text.trim(),
              'port': port.text.trim(),
              'company': company.text.trim(),
              'from': from.text.trim(),
              'through': through.text.trim(),
            }),
            child: const Text('Read from Tally'),
          ),
        ],
      ),
    );
    if (values == null) return;
    try {
      final portNumber = int.tryParse(values['port'] ?? '');
      if (portNumber == null) {
        throw const FormatException('Enter a valid Tally HTTP port.');
      }
      final start = DateTime.tryParse(values['from'] ?? '');
      final end = DateTime.tryParse(values['through'] ?? '');
      if (includeVoucherDates && (start == null || end == null)) {
        throw const FormatException(
          'Enter voucher dates in YYYY-MM-DD format.',
        );
      }
      final source = await const TallyLiveImportClient().export(
        host: values['host'] ?? '',
        port: portNumber,
        company: values['company'] ?? '',
        kind: includeVoucherDates
            ? TallyExportKind.vouchers
            : TallyExportKind.masters,
        from: start,
        through: end,
      );
      await _importSpreadsheet(
        'live-tally-export.xml',
        type,
        sourceOverride: source,
        sourceLabel: 'Tally XML',
      );
    } catch (error) {
      _notice(
        'Tally import failed: ${error.toString().replaceFirst('Exception: ', '')}',
      );
    }
  }

  Future<void> _connectTallyOdbcAndImport(String type) async {
    if (!_can('import')) {
      _notice('Your account cannot import from Tally.');
      return;
    }
    final dsn = TextEditingController(text: 'TallyODBC64_9000');
    final startOfYear = accountingYearStart(data['business'] as Map?);
    final today = DateTime.now();
    final from = TextEditingController(
      text:
          '${startOfYear.year.toString().padLeft(4, '0')}-${startOfYear.month.toString().padLeft(2, '0')}-${startOfYear.day.toString().padLeft(2, '0')}',
    );
    final through = TextEditingController(
      text:
          '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}',
    );
    final isVoucherImport = type.startsWith('Tally ');
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Connect to Tally ODBC'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Keep TallyPrime open with the company loaded and ODBC enabled. This uses read-only SELECT queries. Install the matching 64-bit Tally ODBC driver. Imported ledger balances and stock are used as starting balances; voucher history is archived without replaying changes.',
              ),
              const SizedBox(height: 14),
              TextField(
                controller: dsn,
                decoration: const InputDecoration(
                  labelText: 'Tally ODBC data source name',
                  hintText: 'TallyODBC64_9000',
                ),
              ),
              if (isVoucherImport) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: from,
                  decoration: const InputDecoration(
                    labelText: 'Voucher history from (YYYY-MM-DD)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: through,
                  decoration: const InputDecoration(
                    labelText: 'Voucher history through (YYYY-MM-DD)',
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, {
              'dsn': dsn.text.trim(),
              'from': from.text.trim(),
              'through': through.text.trim(),
            }),
            child: const Text('Read from Tally'),
          ),
        ],
      ),
    );
    if (values == null) return;
    try {
      final dsnValue = values['dsn'] ?? '';
      final isVoucher = isVoucherImport;
      final start = DateTime.tryParse(values['from'] ?? '');
      final end = DateTime.tryParse(values['through'] ?? '');
      if (isVoucher && (start == null || end == null || start.isAfter(end))) {
        throw const FormatException(
          'Enter a valid voucher date range in YYYY-MM-DD format.',
        );
      }
      final table = isVoucher
          ? 'Vouchers'
          : type == 'Products'
          ? 'StockItem'
          : 'Ledger';
      final rows = await const TallyOdbcClient().readTable(
        dsn: dsnValue,
        table: table,
      );
      if (isVoucher) {
        final kind = switch (type) {
          'Tally sales history' => 'Sales',
          'Tally purchase history' => 'Purchases',
          'Tally receipts history' => 'Receipts',
          'Tally payments history' => 'Payments',
          'Tally journals history' => 'Journals',
          'Tally credit note history' => 'Credit notes',
          'Tally debit note history' => 'Debit notes',
          'Tally other voucher history' => 'Other vouchers',
          _ => throw const FormatException(
            'Choose a supported Tally history type.',
          ),
        };
        final vouchers = tallyOdbcVoucherRows(rows, kind: kind).where((
          voucher,
        ) {
          final date = DateTime.tryParse('${voucher['date']}');
          return date != null &&
              !date.isBefore(DateTime(start!.year, start.month, start.day)) &&
              !date.isAfter(DateTime(end!.year, end.month, end.day));
        }).toList();
        if (vouchers.isEmpty) {
          _notice(
            'No matching $kind vouchers were returned by the Tally ODBC table.',
          );
          return;
        }
        final merged = mergeTallyOdbcVoucherHistory(
          data,
          vouchers: vouchers,
          kind: kind,
          actor: '${currentUser['username'] ?? 'Owner'}',
          createId: _id,
        );
        if (merged.imported > 0) {
          await _commit(
            merged.data,
            action: 'Tally ODBC voucher history imported',
            detail:
                '${merged.imported} $kind vouchers · ${merged.skipped} duplicates skipped',
          );
        }
        _notice(
          'Imported ${merged.imported} historical $kind vouchers. Summary history only; stock, balances, and accounting were not changed. Skipped ${merged.skipped}.',
        );
        return;
      }
      final grid = tallyOdbcMasterRows(rows, importType: type);
      if (grid.length < 2) {
        _notice(
          'No matching $type rows were returned by Tally ODBC. Check the selected company and ledger groups.',
        );
        return;
      }
      await _importSpreadsheet(
        'tally-odbc.csv',
        type,
        sourceOverride: tallyOdbcRowsAsCsv(grid),
        sourceFormat: 'csv',
        sourceLabel: 'Tally ODBC',
      );
    } catch (error) {
      _notice(
        'Tally ODBC import failed: ${error.toString().replaceFirst('FormatException: ', '')}',
      );
    }
  }

  Future<void> _importSpreadsheet(
    String path,
    String type, {
    String? sourceOverride,
    String? sourceFormat,
    String sourceLabel = 'Spreadsheet',
  }) async {
    try {
      final input = File(path);
      final extension =
          sourceFormat ??
          (sourceOverride == null
              ? input.path.split('.').last.toLowerCase()
              : 'xml');
      final source =
          sourceOverride ??
          (extension == 'csv' || extension == 'xml'
              ? await input.readAsString()
              : '');
      if (type.startsWith('GSTR-2') &&
          !const {'csv', 'xlsx', 'xls'}.contains(extension)) {
        throw const FormatException(
          'Choose the GSTN statement table downloaded as an Excel or CSV file.',
        );
      }
      if (type.startsWith('Tally ')) {
        if (extension != 'xml') {
          throw const FormatException(
            'Tally voucher history requires a Tally XML voucher export.',
          );
        }
        await _importTallyVoucherHistory(
          input,
          type,
          sourceOverride: sourceOverride,
        );
        return;
      }
      if (type.startsWith('CSV/Excel ') &&
          !const {'csv', 'xlsx', 'xls'}.contains(extension)) {
        throw const FormatException(
          'Choose a CSV or Excel file for transaction history import.',
        );
      }
      final rows = switch (extension) {
        'csv' => _parseCsv(source),
        'xml' => parseTallyMasterRows(source, importType: type),
        'xlsx' || 'xls' => parseExcelRows(await input.readAsBytes()),
        _ => throw const FormatException(
          'Choose a CSV, Excel, or Tally XML file.',
        ),
      };
      if (rows.length < 2) {
        throw const FormatException(
          'The file needs a header and at least one row.',
        );
      }
      final headers = rows.first.map(_normalHeader).toList();
      final fieldAliases = type.startsWith('CSV/Excel ')
          ? const <String, List<String>>{
              'documentNumber': [
                'documentnumber',
                'invoicenumber',
                'invoiceno',
                'billnumber',
                'billno',
                'vouchernumber',
                'voucherno',
                'referencenumber',
                'reference',
                'number',
                'bill',
                'invoice',
              ],
              'date': ['date', 'documentdate', 'invoicedate', 'billdate'],
              'contact': [
                'contact',
                'customer',
                'supplier',
                'party',
                'ledger',
                'contactname',
                'partyname',
              ],
              'product': [
                'product',
                'productname',
                'item',
                'itemname',
                'stockitem',
                'stockitemname',
              ],
              'sku': ['sku', 'barcode', 'itemcode', 'productcode', 'partno'],
              'quantity': ['quantity', 'qty', 'billedqty', 'actualqty'],
              'unit': ['unit', 'uom'],
              'unitPrice': [
                'unitprice',
                'price',
                'rate',
                'sellingprice',
                'purchaseprice',
              ],
              'discount': ['discount', 'discountamount', 'linediscount'],
              'taxRate': ['taxrate', 'gstrate', 'gstpercent', 'rateofgst'],
              'lineTax': ['linetax', 'itemtax', 'taxamount', 'gstamount'],
              'lineAmount': ['lineamount', 'itemamount', 'netlineamount'],
              'documentAmount': [
                'documentamount',
                'invoiceamount',
                'grandtotal',
                'billamount',
                'totalamount',
                'total',
                'amount',
              ],
              'paidAmount': ['paidamount', 'amountpaid', 'settledamount'],
              'paymentMode': ['paymentmode', 'paidby', 'modeofpayment'],
              'dueDate': ['duedate', 'paymentduedate'],
              'note': ['note', 'narration', 'description', 'remarks'],
              'account': ['account', 'ledgername', 'ledger', 'accountname'],
              'debit': ['debit', 'debitamount', 'dr'],
              'credit': ['credit', 'creditamount', 'cr'],
            }
          : type == 'Products'
          ? const <String, List<String>>{
              'name': [
                'name',
                'product',
                'productname',
                'item',
                'itemname',
                'stockitemname',
              ],
              'sku': ['sku', 'barcode', 'code', 'itemcode', 'partno'],
              'hsn': ['hsn', 'hsncode', 'sac'],
              'category': ['category', 'group', 'itemgroup'],
              'unit': ['unit', 'uom'],
              'cost': ['cost', 'purchaseprice', 'rate', 'buyprice'],
              'averageCost': [
                'averagecost',
                'weightedaveragecost',
                'avgcost',
                'averageunitcost',
              ],
              'price': ['price', 'sellingprice', 'saleprice'],
              'stock': ['stock', 'quantity', 'openingstock', 'qty'],
              'minimum': ['minimum', 'minstock', 'reorderlevel'],
              'supplierLeadTimeDays': [
                'supplierleadtimedays',
                'leadtimedays',
                'supplierleadtime',
                'leadtime',
              ],
              'tax': ['tax', 'gst', 'gstrate', 'taxrate'],
              'gstTreatment': [
                'gsttreatment',
                'taxcategory',
                'supplytreatment',
                'gstcategory',
              ],
            }
          : type.startsWith('GSTR-2')
          ? const <String, List<String>>{
              'supplierGstin': [
                'suppliergstin',
                'gstinofsupplier',
                'suppliergstnumber',
                'gstin',
              ],
              'name': ['suppliername', 'supplier', 'tradelegalname', 'name'],
              'documentNumber': [
                'documentnumber',
                'invoicenumber',
                'invoiceno',
                'documentno',
                'billnumber',
                'inum',
              ],
              'documentDate': [
                'documentdate',
                'invoicedate',
                'billdate',
                'date',
                'idt',
              ],
              'documentType': [
                'documenttype',
                'typeofdocument',
                'doctype',
                'type',
              ],
              'taxable': ['taxablevalue', 'taxableamount', 'taxable', 'txval'],
              'igst': ['igst', 'integratedtax', 'integratedtaxamount', 'iamt'],
              'cgst': ['cgst', 'centraltax', 'centraltaxamount', 'camt'],
              'sgst': [
                'sgst',
                'statetax',
                'stateuttax',
                'stateuttaxamount',
                'samt',
              ],
              'cess': ['cess', 'cessamount', 'csamt'],
            }
          : const <String, List<String>>{
              'name': [
                'name',
                'customer',
                'supplier',
                'party',
                'contactname',
                'product',
                'productname',
                'item',
              ],
              'phone': ['phone', 'mobile', 'contact', 'contactnumber'],
              'address': ['address', 'mailingaddress'],
              'gstin': ['gstin', 'gstnumber'],
              'gstState': ['gststate', 'statecode', 'placeofsupply'],
              'balance': ['balance', 'due', 'openingbalance'],
              'creditLimit': [
                'creditlimit',
                'maximumcredit',
                'maxcredit',
                'creditallowed',
                'limit',
              ],
              'balanceSide': [
                'balanceside',
                'openingbalanceside',
                'debitcredit',
                'drcr',
              ],
              'balanceDebit': [
                'openingbalancedebit',
                'balancedebit',
                'debitbalance',
                'openingdebit',
              ],
              'balanceCredit': [
                'openingbalancecredit',
                'balancecredit',
                'creditbalance',
                'openingcredit',
              ],
            };
      final mappingAliases = type.startsWith('CSV/Excel ')
          ? Map<String, List<String>>.fromEntries(
              fieldAliases.entries.where((entry) {
                final shared = {'documentNumber', 'date', 'contact', 'note'};
                final transaction = {
                  'product',
                  'sku',
                  'quantity',
                  'unit',
                  'unitPrice',
                  'discount',
                  'taxRate',
                  'lineTax',
                  'lineAmount',
                  'documentAmount',
                  'paidAmount',
                  'paymentMode',
                  'dueDate',
                };
                final journal = {'account', 'debit', 'credit'};
                final selected =
                    type.endsWith('receipts history') ||
                        type.endsWith('payments history')
                    ? {...shared, 'documentAmount', 'paymentMode'}
                    : type.endsWith('journals history')
                    ? {...shared, ...journal}
                    : {...shared, ...transaction};
                return selected.contains(entry.key);
              }),
            )
          : fieldAliases;
      final requiredHistoryFields = type.startsWith('CSV/Excel ')
          ? type.endsWith('receipts history') ||
                    type.endsWith('payments history')
                ? const {'date', 'documentAmount'}
                : type.endsWith('journals history')
                ? const {'date', 'account', 'debit', 'credit'}
                : const {'date'}
          : const <String>{};
      final mapping = await _chooseImportColumns(
        rows.first,
        headers,
        mappingAliases,
        requiredField: type.startsWith('GSTR-2')
            ? 'supplierGstin'
            : type.startsWith('CSV/Excel ')
            ? 'documentNumber'
            : 'name',
        requiredFields: requiredHistoryFields,
      );
      if (mapping == null) return;
      if (type.startsWith('CSV/Excel ')) {
        final historyKind = type.substring('CSV/Excel '.length);
        var postJournalRecords = false;
        var importedAccountTypes = <String, String>{};
        if (historyKind == 'journals history') {
          final selectedMode = await _chooseJournalImportMode();
          if (selectedMode == null) return;
          postJournalRecords = selectedMode;
          if (postJournalRecords) {
            final accountColumn = mapping['account'];
            final sourceAccounts = rows
                .skip(1)
                .map(
                  (cells) =>
                      accountColumn == null || accountColumn >= cells.length
                      ? ''
                      : cells[accountColumn].trim(),
                )
                .where((name) => name.isNotEmpty)
                .toSet();
            importedAccountTypes =
                await _chooseImportedAccountTypes(sourceAccounts) ??
                <String, String>{};
            if (sourceAccounts.any((name) {
              final known = chartOfAccounts(data).keys.any(
                (account) => account.toLowerCase() == name.toLowerCase(),
              );
              return !known && !importedAccountTypes.containsKey(name);
            })) {
              return;
            }
          }
        }
        final confirmed = await _confirmImport(
          title: 'Import $historyKind',
          sourceRows: rows.length - 1,
          explanation: postJournalRecords
              ? 'Only balanced journal vouchers will be posted. Existing chart accounts keep their classifications; new accounts use the types you selected. Do not post vouchers already represented by existing Aangan entries.'
              : 'These rows will be added as reference history. They will not change current stock, invoice dues, payment allocations, or accounting balances.',
        );
        if (!confirmed) return;
        await _importTabularTransactionHistory(
          rows,
          mapping,
          type,
          postJournalRecords: postJournalRecords,
          importedAccountTypes: importedAccountTypes,
        );
        return;
      }
      if (type.startsWith('GSTR-2')) {
        await _importGstrStatementRows(rows, mapping, fieldAliases, type);
        return;
      }
      final confirmed = await _confirmImport(
        title: 'Import $type',
        sourceRows: rows.length - 1,
        explanation: type == 'Products'
            ? 'Products with duplicate SKU or invalid stock, prices, or GST fields will be skipped. Opening stock creates stock movements and accounting entries.'
            : 'Existing contacts with the same phone number will be skipped. Opening balances preserve Dr/Cr sides; customer and supplier advances post to their correct accounts.',
      );
      if (!confirmed) return;
      final draft = _draft();
      final target = type == 'Products'
          ? draft['products'] as List
          : draft['contacts'] as List;
      var imported = 0;
      var skipped = 0;
      for (final cells in rows.skip(1)) {
        final row = mapImportRow(
          cells: cells,
          fieldAliases: fieldAliases,
          mapping: mapping,
        );
        String value(List<String> candidates) =>
            row.entries
                .where((e) => candidates.contains(e.key))
                .map((e) => e.value)
                .firstOrNull ??
            '';
        double numeric(List<String> candidates) {
          final raw = value(candidates).trim();
          if (raw.isEmpty) return 0;
          final negative = raw.startsWith('(') && raw.endsWith(')');
          final parsed = double.tryParse(
            raw
                .replaceAll(',', '')
                .replaceAll('₹', '')
                .replaceAll('%', '')
                .replaceAll('(', '')
                .replaceAll(')', '')
                .trim(),
          );
          if (parsed == null || !parsed.isFinite) return double.nan;
          return negative ? -parsed.abs() : parsed;
        }

        final name = value([
          'name',
          'product',
          'productname',
          'customer',
          'supplier',
          'party',
          'item',
        ]);
        if (name.isEmpty) continue;
        if (type == 'Products') {
          final unit = value(['unit', 'uom']);
          final sku = value(['sku', 'barcode', 'code', 'itemcode', 'partno']);
          final category = value(['category', 'group', 'itemgroup']);
          final normalizedSku = sku.trim().toLowerCase();
          final normalizedName = name.trim().toLowerCase();
          final normalizedUnit = unit.trim().toLowerCase();
          if ((draft['products'] as List).any((p) {
            final savedSku = '${p['sku'] ?? ''}'.trim().toLowerCase();
            if (normalizedSku.isNotEmpty && savedSku == normalizedSku) {
              return true;
            }
            return normalizedSku.isEmpty &&
                savedSku.isEmpty &&
                '${p['name'] ?? ''}'.trim().toLowerCase() == normalizedName &&
                '${p['category'] ?? ''}'.trim().toLowerCase() ==
                    category.trim().toLowerCase() &&
                '${p['unit'] ?? ''}'.trim().toLowerCase() == normalizedUnit;
          })) {
            skipped++;
            continue;
          }
          final stock = numeric(['stock', 'quantity', 'openingstock', 'qty']);
          final cost = numeric(['cost', 'purchaseprice', 'rate', 'buyprice']);
          final averageCostRaw = value([
            'averageCost',
            'averagecost',
            'weightedaveragecost',
            'avgcost',
            'averageunitcost',
          ]).trim();
          final averageCost = averageCostRaw.isEmpty
              ? cost
              : numeric([
                  'averageCost',
                  'averagecost',
                  'weightedaveragecost',
                  'avgcost',
                  'averageunitcost',
                ]);
          final price = numeric(['price', 'sellingprice', 'saleprice']);
          final minimum = numeric(['minimum', 'minstock', 'reorderlevel']);
          final tax = numeric(['tax', 'gst', 'gstrate', 'taxrate']);
          final importedTreatment = value([
            'gstTreatment',
            'gsttreatment',
            'taxcategory',
            'supplytreatment',
            'gstcategory',
          ]);
          final treatment = importedTreatment.isEmpty
              ? (tax == 0 ? 'Nil-rated' : 'Taxable')
              : importedTreatment;
          final leadTime = numeric([
            'supplierleadtimedays',
            'leadtimedays',
            'supplierleadtime',
            'leadtime',
          ]);
          final openingValue = stock * averageCost;
          if (![
                stock,
                cost,
                averageCost,
                price,
                minimum,
                tax,
                leadTime,
                openingValue,
              ].every((number) => number.isFinite) ||
              stock < 0 ||
              cost < 0 ||
              averageCost < 0 ||
              price < 0 ||
              minimum < 0 ||
              tax < 0 ||
              tax > 100 ||
              leadTime < 0 ||
              leadTime > 365 ||
              !gstTreatmentOptions.contains(treatment) ||
              (treatment == 'Taxable' && tax == 0) ||
              (treatment != 'Taxable' && tax != 0)) {
            skipped++;
            continue;
          }
          final id = _id();
          target.add({
            'id': id,
            'name': name,
            'sku': sku,
            'hsn': value(['hsn', 'hsncode', 'sac']),
            'category': category,
            'unit': unit.isEmpty ? 'pcs' : unit,
            'cost': cost,
            'averageCost': averageCost,
            'price': price,
            'stock': stock,
            'minimum': minimum,
            'supplierLeadTimeDays': leadTime > 0 ? leadTime : 14,
            'tax': tax,
            'gstTreatment': treatment,
          });
          if (stock > 0) {
            final timestamp = DateTime.now().toIso8601String();
            (draft['stockMovements'] as List).insert(0, {
              'id': '$id-import-opening',
              'productId': id,
              'product': name,
              'type': 'Opening stock',
              'quantity': stock,
              'before': 0,
              'after': stock,
              'reference': 'Spreadsheet import',
              'date': timestamp,
              'user': currentUser['username'] ?? 'Owner',
            });
            (draft['journals'] as List).insert(0, {
              'id': 'IMPORT-STOCK-$id',
              'reference': 'Opening stock · $name',
              'date': timestamp,
              'user': currentUser['username'] ?? 'Owner',
              'entries': [
                {'account': 'Inventory', 'debit': openingValue, 'credit': 0},
                {
                  'account': 'Opening balance',
                  'debit': 0,
                  'credit': openingValue,
                },
              ],
            });
          }
        } else {
          final contactType = type == 'Customers' ? 'Customer' : 'Supplier';
          final phone = value(['phone', 'mobile', 'contact']);
          final gstin = value(['gstin', 'gstnumber']).trim().toUpperCase();
          final normalizedPhone = phone.replaceAll(RegExp(r'\D'), '');
          final address = value(['address']);
          if ((draft['contacts'] as List).any((p) {
            if (p['type'] != contactType) return false;
            final savedGstin = '${p['gstin'] ?? ''}'.trim().toUpperCase();
            final savedPhone = '${p['phone'] ?? ''}'.replaceAll(
              RegExp(r'\D'),
              '',
            );
            if (gstin.isNotEmpty && gstin == savedGstin) return true;
            if (normalizedPhone.isNotEmpty && normalizedPhone == savedPhone) {
              return true;
            }
            return gstin.isEmpty &&
                savedGstin.isEmpty &&
                normalizedPhone.isEmpty &&
                savedPhone.isEmpty &&
                '${p['name'] ?? ''}'.trim().toLowerCase() ==
                    name.trim().toLowerCase() &&
                '${p['address'] ?? ''}'.trim().toLowerCase() ==
                    address.trim().toLowerCase();
          })) {
            skipped++;
            continue;
          }
          final parsedOpeningBalance = parseOpeningBalanceColumns(
            amount: value(['balance', 'due', 'openingbalance']),
            side: value([
              'balanceside',
              'openingbalanceside',
              'debitcredit',
              'drcr',
            ]),
            debit: value([
              'balanceDebit',
              'openingbalancedebit',
              'balancedebit',
              'debitbalance',
              'openingdebit',
            ]),
            credit: value([
              'balanceCredit',
              'openingbalancecredit',
              'balancecredit',
              'creditbalance',
              'openingcredit',
            ]),
            defaultSide: contactType == 'Customer' ? 'Dr' : 'Cr',
          );
          if (!parsedOpeningBalance.isValid) {
            skipped++;
            continue;
          }
          final openingBalance = parsedOpeningBalance.signedAmount;
          final openingBalanceAbs = openingBalance.abs();
          final creditLimit = numeric([
            'creditLimit',
            'creditlimit',
            'maximumcredit',
            'maxcredit',
            'creditallowed',
            'limit',
          ]);
          if (!creditLimit.isFinite || creditLimit < 0) {
            skipped++;
            continue;
          }
          final id = _id();
          target.add({
            'id': id,
            'name': name,
            'phone': phone,
            'address': address,
            'gstin': gstin,
            'gstState': value(['gststate', 'statecode', 'placeofsupply']),
            'balance': openingBalance,
            'creditLimit': creditLimit,
            'type': contactType,
          });
          if (openingBalanceAbs > 0) {
            (draft['journals'] as List).insert(0, {
              'id': 'IMPORT-OPENING-$id',
              'reference': 'Opening balance · $name',
              'date': DateTime.now().toIso8601String(),
              'user': currentUser['username'] ?? 'Owner',
              'entries': contactOpeningBalanceEntries(
                contactType: contactType,
                signedBalance: openingBalance,
              ),
            });
          }
        }
        imported++;
      }
      await _commit(
        draft,
        action: '$sourceLabel imported',
        detail: '$imported $type · $skipped skipped',
      );
      _notice(
        'Imported $imported $type. Skipped $skipped duplicate or invalid rows.',
      );
    } catch (e) {
      _notice(
        'Import could not be completed: ${e.toString().replaceFirst('FormatException: ', '')}',
      );
    }
  }

  Future<bool> _confirmImport({
    required String title,
    required int sourceRows,
    required String explanation,
    bool controlOnly = false,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  controlOnly
                      ? 'No vouchers will be imported. This records the Day Book control comparison only.'
                      : '$sourceRows source rows will be reviewed.',
                ),
                const SizedBox(height: 10),
                Text(explanation),
                const SizedBox(height: 10),
                const Text(
                  'The import is saved as one workspace change. Duplicate or invalid rows are skipped and reported afterward.',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(
                controlOnly ? 'Record control check' : 'Continue import',
              ),
            ),
          ],
        ),
      ) ??
      false;

  Future<bool?> _chooseJournalImportMode() => showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Import journal vouchers'),
      content: const SizedBox(
        width: 440,
        child: Text(
          'Choose how these source journals should be used. Posting balanced journals adds them to accounting statements and ledgers. Keep reference history if the vouchers are incomplete or already represented in Aangan.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        OutlinedButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Keep as history'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Post balanced journals'),
        ),
      ],
    ),
  );

  Future<TallyVoucherSourceControlCheck?> _collectTallyVoucherSourceControl({
    required String kind,
    required List<Map<String, dynamic>> vouchers,
    required TallyVoucherImportAssessment assessment,
    required int rejectedVoucherCount,
    required int unusableInventoryLineCount,
  }) async {
    final from = TextEditingController();
    final through = TextEditingController();
    final voucherCount = TextEditingController();
    final amount = TextEditingController();
    String? validationError;
    try {
      return await showDialog<TallyVoucherSourceControlCheck>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, refresh) => AlertDialog(
            title: const Text('Compare Tally Day Book controls'),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      vouchers.isEmpty
                          ? 'No active $kind vouchers were parsed. Enter the active voucher count and amount from the Tally Day Book for the exact period to save a reconciliation check.'
                          : 'Optional: enter the active voucher count and amount from the Tally Day Book for the same voucher type and exact export period. Imported transactions remain history only.',
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'A match is only a control-total comparison. It cannot prove every voucher is present or that opening balances align.',
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: from,
                      decoration: const InputDecoration(
                        labelText: 'Tally period from (YYYY-MM-DD)',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: through,
                      decoration: const InputDecoration(
                        labelText: 'Tally period through (YYYY-MM-DD)',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: voucherCount,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Day Book active voucher count',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: amount,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Day Book amount total',
                      ),
                    ),
                    if (validationError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        validationError!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel import'),
              ),
              if (vouchers.isNotEmpty)
                OutlinedButton(
                  onPressed: () => Navigator.pop(
                    ctx,
                    TallyVoucherSourceControlCheck.notProvided(),
                  ),
                  child: const Text('Continue without controls'),
                ),
              FilledButton(
                onPressed: () {
                  final count = int.tryParse(voucherCount.text.trim());
                  final sourceAmount = double.tryParse(amount.text.trim());
                  if (count == null ||
                      count < 0 ||
                      sourceAmount == null ||
                      !sourceAmount.isFinite ||
                      sourceAmount < 0) {
                    refresh(() {
                      validationError = 'Enter a non-negative whole voucher count and amount.';
                    });
                    return;
                  }
                  final check = compareTallyVoucherSourceControl(
                    vouchers: vouchers,
                    importedAmount: assessment.amountTotal,
                    periodFrom: from.text.trim(),
                    periodThrough: through.text.trim(),
                    sourceVoucherCount: count,
                    sourceAmount: sourceAmount,
                    rejectedVoucherCount: rejectedVoucherCount,
                    unusableInventoryLineCount: unusableInventoryLineCount,
                  );
                  if (!check.periodValid) {
                    refresh(() {
                      validationError =
                          'Enter valid ISO dates in ascending order.';
                    });
                    return;
                  }
                  Navigator.pop(ctx, check);
                },
                child: const Text('Compare and continue'),
              ),
            ],
          ),
        ),
      );
    } finally {
      from.dispose();
      through.dispose();
      voucherCount.dispose();
      amount.dispose();
    }
  }

  Future<Map<String, String>?> _chooseImportedAccountTypes(
    Set<String> accounts,
  ) async {
    final known = chartOfAccounts(data).keys
        .map((account) => account.toLowerCase())
        .toSet();
    final unknown =
        accounts
            .where((account) => !known.contains(account.toLowerCase()))
            .toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    if (unknown.isEmpty) return <String, String>{};
    final selected = <String, String>{
      for (final name in unknown) name: 'Expense',
    };
    return showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('Classify imported accounts'),
          content: SizedBox(
            width: 520,
            height: 420,
            child: ListView(
              children: [
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'Choose the accounting type for each source account. Existing accounts keep their saved type.',
                  ),
                ),
                for (final name in unknown)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: DropdownButtonFormField<String>(
                      initialValue: selected[name],
                      decoration: InputDecoration(labelText: name),
                      items: accountTypes
                          .map(
                            (type) => DropdownMenuItem(
                              value: type,
                              child: Text(type),
                            ),
                          )
                          .toList(),
                      onChanged: (type) => refresh(() {
                        if (type != null) selected[name] = type;
                      }),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, Map.from(selected)),
              child: const Text('Use these account types'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _importTabularTransactionHistory(
    List<List<String>> rows,
    Map<String, int> mapping,
    String importType, {
    bool postJournalRecords = false,
    Map<String, String> importedAccountTypes = const {},
  }) async {
    final kind = importType.substring('CSV/Excel '.length);
    final sale = kind == 'sales history';
    final purchase = kind == 'purchase history';
    final receipt = kind == 'receipts history';
    final payment = kind == 'payments history';
    final journal = kind == 'journals history';
    if (!(sale || purchase || receipt || payment || journal)) {
      throw const FormatException(
        'Choose a supported transaction history type.',
      );
    }
    String cell(List<String> cells, String field) {
      final index = mapping[field];
      return index == null || index < 0 || index >= cells.length
          ? ''
          : cells[index].trim();
    }

    double money(String raw) {
      final negative = raw.trim().startsWith('(') && raw.trim().endsWith(')');
      final number =
          double.tryParse(
            raw
                .replaceAll(',', '')
                .replaceAll('₹', '')
                .replaceAll(RegExp(r'[^0-9.\-]'), ''),
          ) ??
          0;
      return negative ? -number.abs() : number;
    }

    double strictMoney(String raw) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return 0;
      final negative = trimmed.startsWith('(') && trimmed.endsWith(')');
      final number = double.tryParse(
        trimmed
            .replaceAll(',', '')
            .replaceAll('₹', '')
            .replaceAll(RegExp(r'[^0-9.\-]'), ''),
      );
      if (number == null || !number.isFinite) return double.nan;
      return negative ? -number.abs() : number;
    }

    DateTime? dateValue(String raw) {
      final parsed = DateTime.tryParse(raw.trim());
      if (parsed != null) return parsed;
      final match = RegExp(r'^(\d{1,2})[./-](\d{1,2})[./-](\d{2,4})$')
          .firstMatch(raw.trim());
      if (match != null) {
        var year = int.parse(match.group(3)!);
        if (year < 100) year += year < 50 ? 2000 : 1900;
        return DateTime.tryParse(
          '${year.toString().padLeft(4, '0')}-${match.group(2)!.padLeft(2, '0')}-${match.group(1)!.padLeft(2, '0')}',
        );
      }
      final serial = double.tryParse(raw.replaceAll(',', ''));
      if (serial != null && serial >= 20000 && serial <= 100000) {
        return DateTime(1899, 12, 30).add(Duration(days: serial.floor()));
      }
      return null;
    }

    String norm(String value) => value.trim().toLowerCase();

    final draft = _draft();
    final contacts = (draft['contacts'] as List).cast<Map>();
    final products = (draft['products'] as List).cast<Map>();
    final actor = '${currentUser['username'] ?? 'Owner'}';
    final dedupe = <String>{};
    for (final key in ['sales', 'purchases', 'payments', 'journals']) {
      for (final record in (draft[key] as List).whereType<Map>()) {
        if (record['legacySource'] != 'CSV/Excel') continue;
        final number = '${record['sourceVoucherNumber'] ?? ''}';
        final date = '${record['date'] ?? ''}'.split('T').first;
        final type = '${record['sourceVoucherType'] ?? ''}'.toLowerCase();
        if (number.isNotEmpty) dedupe.add('$type|${norm(number)}|$date');
      }
    }
    var imported = 0;
    var skipped = 0;
    if (receipt || payment) {
      final target = draft['payments'] as List;
      for (final cells in rows.skip(1)) {
        final number = cell(cells, 'documentNumber');
        final date = dateValue(cell(cells, 'date'));
        final value = money(cell(cells, 'documentAmount')).abs();
        if (number.isEmpty || date == null || value <= 0) {
          skipped++;
          continue;
        }
        final day = date.toIso8601String().split('T').first;
        final type = receipt ? 'Receipt' : 'Payment';
        if (!dedupe.add('${type.toLowerCase()}|${norm(number)}|$day')) {
          skipped++;
          continue;
        }
        final contactName = cell(cells, 'contact');
        final contactType = receipt ? 'Customer' : 'Supplier';
        final contact = contacts
            .where(
              (candidate) =>
                  candidate['type'] == contactType &&
                  norm('${candidate['name']}') == norm(contactName),
            )
            .firstOrNull;
        final mode = cell(cells, 'paymentMode');
        target.insert(0, {
          'id': _id(),
          'sourceVoucherNumber': number,
          'sourceVoucherType': type,
          'legacySource': 'CSV/Excel',
          'legacyImported': true,
          'contactId': contact?['id'],
          'contact': contactName,
          'type': receipt ? 'Received' : 'Paid',
          'amount': value,
          'date': date.toIso8601String(),
          'note': cell(cells, 'note'),
          'paymentMode':
              const {'cash', 'bank', 'upi'}.contains(mode.toLowerCase())
              ? '${mode[0].toUpperCase()}${mode.substring(1).toLowerCase()}'
              : 'Bank',
          'reference': number,
          'allocations': <dynamic>[],
          'unallocated': 0.0,
          'settlementMigrated': false,
          'createdBy': actor,
        });
        imported++;
      }
    } else if (journal) {
      final existingAccounts = chartOfAccounts(draft);
      final accountNamesByKey = <String, String>{
        for (final name in existingAccounts.keys) name.toLowerCase(): name,
      };
      for (final entry in importedAccountTypes.entries) {
        final name = entry.key.trim();
        if (name.isEmpty || accountNamesByKey.containsKey(name.toLowerCase())) {
          continue;
        }
        (draft['chartOfAccounts'] as List).add({
          'name': name,
          'type': entry.value,
          'createdAt': DateTime.now().toIso8601String(),
          'importedFrom': 'CSV/Excel journal import',
        });
        accountNamesByKey[name.toLowerCase()] = name;
      }
      final grouped = <String, Map<String, dynamic>>{};
      for (final cells in rows.skip(1)) {
        final number = cell(cells, 'documentNumber');
        final date = dateValue(cell(cells, 'date'));
        final sourceAccount = cell(cells, 'account');
        final account =
            accountNamesByKey[sourceAccount.toLowerCase()] ?? sourceAccount;
        final debit = strictMoney(cell(cells, 'debit'));
        final credit = strictMoney(cell(cells, 'credit'));
        if (number.isEmpty ||
            date == null ||
            account.isEmpty ||
            !debit.isFinite ||
            !credit.isFinite ||
            debit < 0 ||
            credit < 0 ||
            (debit > 0 && credit > 0)) {
          skipped++;
          continue;
        }
        final day = date.toIso8601String().split('T').first;
        final key = 'journal|${norm(number)}|$day';
        final group = grouped.putIfAbsent(
          key,
          () => {
            'number': number,
            'date': date,
            'note': cell(cells, 'note'),
            'entries': <Map<String, dynamic>>[],
          },
        );
        if (debit != 0 || credit != 0) {
          (group['entries'] as List<Map<String, dynamic>>).add({
            'account': account,
            'debit': debit,
            'credit': credit,
          });
        }
      }
      final target = draft['journals'] as List;
      for (final item in grouped.entries) {
        final group = item.value;
        final entries = group['entries'] as List<Map<String, dynamic>>;
        final debit = entries.fold<double>(
          0,
          (sum, row) => sum + _number(row['debit']),
        );
        final credit = entries.fold<double>(
          0,
          (sum, row) => sum + _number(row['credit']),
        );
        final priorArchive = dedupe.contains(item.key) && postJournalRecords
            ? target.cast<Map>().where((record) {
                final identity = '${record['sourceVoucherType'] ?? ''}'
                    .toLowerCase();
                final date = '${record['date'] ?? ''}'.split('T').first;
                return record['legacyImported'] == true &&
                    record['legacySource'] == 'CSV/Excel' &&
                    identity == 'journal' &&
                    norm('${record['sourceVoucherNumber'] ?? ''}') ==
                        norm('${group['number']}') &&
                    date ==
                        (group['date'] as DateTime)
                            .toIso8601String()
                            .split('T')
                            .first;
              }).firstOrNull
            : null;
        if ((dedupe.contains(item.key) && priorArchive == null) ||
            entries.length < 2 ||
            debit <= 0 ||
            (debit - credit).abs() > 0.01) {
          skipped++;
          continue;
        }
        if (priorArchive != null) target.remove(priorArchive);
        dedupe.add(item.key);
        target.insert(0, {
          'id': _id(),
          'reference': 'Imported journal · ${group['number']}',
          'sourceVoucherNumber': group['number'],
          'sourceVoucherType': 'Journal',
          'legacySource': 'CSV/Excel',
          if (!postJournalRecords) 'legacyImported': true,
          if (postJournalRecords) 'importedPosted': true,
          'date': (group['date'] as DateTime).toIso8601String(),
          'user': postJournalRecords ? actor : 'CSV/Excel (historical import)',
          'manual': false,
          'narration': group['note'],
          'entries': entries,
        });
        imported++;
      }
    } else {
      final grouped = <String, Map<String, dynamic>>{};
      for (final cells in rows.skip(1)) {
        final number = cell(cells, 'documentNumber');
        final date = dateValue(cell(cells, 'date'));
        if (number.isEmpty || date == null) {
          skipped++;
          continue;
        }
        final day = date.toIso8601String().split('T').first;
        final type = sale ? 'Sale' : 'Purchase';
        final key = '${type.toLowerCase()}|${norm(number)}|$day';
        final group = grouped.putIfAbsent(
          key,
          () => {
            'number': number,
            'date': date,
            'contact': cell(cells, 'contact'),
            'lines': <Map<String, dynamic>>[],
            'total': money(cell(cells, 'documentAmount')).abs(),
            'paid': money(cell(cells, 'paidAmount')).abs(),
            'dueDate': dateValue(cell(cells, 'dueDate')),
            'paymentMode': cell(cells, 'paymentMode'),
            'note': cell(cells, 'note'),
          },
        );
        final productName = cell(cells, 'product');
        final sku = cell(cells, 'sku');
        final quantity = money(cell(cells, 'quantity')).abs();
        final price = money(cell(cells, 'unitPrice')).abs();
        if (productName.isEmpty && sku.isEmpty && quantity == 0 && price == 0) {
          continue;
        }
        final product = products
            .where(
              (candidate) =>
                  (sku.isNotEmpty &&
                      norm('${candidate['sku']}') == norm(sku)) ||
                  (productName.isNotEmpty &&
                      norm('${candidate['name']}') == norm(productName)),
            )
            .firstOrNull;
        final discount = money(cell(cells, 'discount')).abs();
        final rate = money(cell(cells, 'taxRate')).abs();
        final taxable = (quantity * price - discount)
            .clamp(0, double.infinity)
            .toDouble();
        final tax = money(cell(cells, 'lineTax')).abs();
        final amount = money(cell(cells, 'lineAmount')).abs();
        (group['lines'] as List<Map<String, dynamic>>).add({
          'productId': product?['id'],
          'product': productName.isNotEmpty
              ? productName
              : '${product?['name'] ?? sku}',
          'quantity': quantity,
          'unit': cell(cells, 'unit').isEmpty
              ? '${product?['unit'] ?? 'pcs'}'
              : cell(cells, 'unit'),
          'unitPrice': price,
          'discount': discount,
          'taxRate': rate,
          'tax': tax > 0 ? tax : taxable * rate / 100,
          'amount': amount > 0
              ? amount
              : taxable + (tax > 0 ? tax : taxable * rate / 100),
          'unitCost': sale ? 0.0 : _number(product?['cost']),
          if (sale) 'profitabilityCostUnknown': true,
          'taxType': 'Unclassified',
        });
      }
      final target = draft[sale ? 'sales' : 'purchases'] as List;
      for (final item in grouped.entries) {
        if (!dedupe.add(item.key)) {
          skipped++;
          continue;
        }
        final group = item.value;
        final lines = group['lines'] as List<Map<String, dynamic>>;
        final total = _number(group['total']);
        if (lines.isEmpty && total > 0) {
          lines.add({
            'product': 'Imported summary',
            'quantity': 1.0,
            'unit': '—',
            'unitPrice': total,
            'discount': 0.0,
            'taxRate': 0.0,
            'tax': 0.0,
            'amount': total,
            'unitCost': 0.0,
            if (sale) 'profitabilityCostUnknown': true,
            'taxType': 'Unclassified',
          });
        }
        if (lines.isEmpty) {
          skipped++;
          continue;
        }
        final amountTotal = total > 0
            ? total
            : lines.fold<double>(
                0,
                (sum, line) => sum + _number(line['amount']),
              );
        if (amountTotal <= 0) {
          skipped++;
          continue;
        }
        final contactName = '${group['contact']}';
        final contact = contacts
            .where(
              (candidate) =>
                  candidate['type'] == (sale ? 'Customer' : 'Supplier') &&
                  norm('${candidate['name']}') == norm(contactName),
            )
            .firstOrNull;
        final date = group['date'] as DateTime;
        final mode = '${group['paymentMode']}';
        final subtotal = lines.fold<double>(
          0,
          (sum, line) =>
              sum +
              (_number(line['quantity']) * _number(line['unitPrice']) -
                  _number(line['discount'])),
        );
        final tax = lines.fold<double>(
          0,
          (sum, line) => sum + _number(line['tax']),
        );
        target.insert(0, {
          'id': _id(),
          'number': 'IMPORT-${group['number']}',
          'sourceVoucherNumber': group['number'],
          'sourceVoucherType': sale ? 'Sale' : 'Purchase',
          'legacySource': 'CSV/Excel',
          'legacyImported': true,
          'contactId': contact?['id'],
          'contact': contactName,
          'items': lines,
          'subtotal': subtotal > 0 ? subtotal : amountTotal - tax,
          'tax': tax,
          'cgst': 0.0,
          'sgst': 0.0,
          'igst': 0.0,
          'amount': amountTotal,
          'sourcePaid': _number(group['paid']),
          'paid': 0.0,
          'returnedAmount': 0.0,
          'status': 'Imported history · settlement not migrated',
          'dueDate':
              (group['dueDate'] as DateTime?)?.toIso8601String() ??
              date.toIso8601String(),
          'date': date.toIso8601String(),
          'paymentMode':
              const {'cash', 'bank', 'upi'}.contains(mode.toLowerCase())
              ? '${mode[0].toUpperCase()}${mode.substring(1).toLowerCase()}'
              : 'Credit',
          'note': group['note'],
          'createdBy': actor,
        });
        imported++;
      }
    }
    if (imported == 0) {
      _notice(
        'No valid new historical records were found. Skipped $skipped records.',
      );
      return;
    }
    await _commit(
      draft,
      action: 'CSV/Excel transaction history imported',
      detail: '$kind · $imported documents · $skipped skipped',
    );
    _notice(
      postJournalRecords && journal
          ? 'Posted $imported balanced journal vouchers into accounting; skipped $skipped invalid or duplicate vouchers.'
          : 'Imported $imported historical $kind documents; skipped $skipped invalid or duplicate records. Stock, balances, and live accounting were not changed.',
    );
  }

  Future<Map<String, int>?> _chooseImportColumns(
    List<String> originalHeaders,
    List<String> normalizedHeaders,
    Map<String, List<String>> fieldAliases, {
    String requiredField = 'name',
    Set<String> requiredFields = const <String>{},
  }) async {
    final selected = suggestColumnMapping(normalizedHeaders, fieldAliases);
    String error = '';
    return showDialog<Map<String, int>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('Match spreadsheet columns'),
          content: SizedBox(
            width: 540,
            height: 500,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Check the suggested matches. Unmatched optional fields will be left blank or use their default.',
                ),
                const SizedBox(height: 12),
                if (error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      error,
                      style: const TextStyle(color: Color(0xFFB75B38)),
                    ),
                  ),
                Expanded(
                  child: ListView(
                    children: [
                      for (final field in fieldAliases.entries)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: DropdownButtonFormField<int>(
                            initialValue: selected[field.key]! < 0
                                ? -1
                                : selected[field.key],
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText:
                                  field.key == requiredField ||
                                      requiredFields.contains(field.key)
                                  ? '${field.key} (required)'
                                  : field.key,
                            ),
                            items: [
                              const DropdownMenuItem(
                                value: -1,
                                child: Text('Not in file'),
                              ),
                              for (var i = 0; i < originalHeaders.length; i++)
                                DropdownMenuItem(
                                  value: i,
                                  child: Text(originalHeaders[i]),
                                ),
                            ],
                            onChanged: (value) => refresh(() {
                              selected[field.key] = value ?? -1;
                              error = '';
                            }),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final missing = <String>{
                  requiredField,
                  ...requiredFields,
                }.where((field) => (selected[field] ?? -1) < 0).toList();
                if (missing.isNotEmpty) {
                  refresh(
                    () => error =
                        'Choose the required ${missing.join(', ')} column${missing.length == 1 ? '' : 's'}.',
                  );
                  return;
                }
                Navigator.pop(
                  ctx,
                  Map<String, int>.from(selected)
                    ..removeWhere((_, index) => index < 0),
                );
              },
              child: const Text('Continue import'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _importGstrStatementRows(
    List<List<String>> rows,
    Map<String, int> mapping,
    Map<String, List<String>> fieldAliases,
    String importType,
  ) async {
    final statementType = importType.startsWith('GSTR-2A')
        ? 'GSTR-2A'
        : 'GSTR-2B';
    final registrations = gstRegistrationsForBusiness(
      data['business'] as Map? ?? const {},
    );
    if (registrations.isEmpty) {
      throw const FormatException(
        'Add a business GSTIN before importing a GST portal statement.',
      );
    }
    final periodController = TextEditingController(
      text:
          '${DateTime.now().year.toString().padLeft(4, '0')}-${DateTime.now().month.toString().padLeft(2, '0')}',
    );
    var selectedBusinessGstin = '${registrations.first['gstin']}';
    final selection = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text('$statementType statement details'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: periodController,
                  decoration: const InputDecoration(
                    labelText: 'Return period (YYYY-MM)',
                    hintText: '2026-10',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selectedBusinessGstin,
                  decoration: const InputDecoration(
                    labelText: 'Business GSTIN this statement belongs to',
                  ),
                  items: [
                    for (final registration in registrations)
                      DropdownMenuItem(
                        value: '${registration['gstin']}',
                        child: Text(
                          '${registration['name']} · ${registration['gstin']}',
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    refresh(() => selectedBusinessGstin = value);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, {
                'period': periodController.text.trim(),
                'businessGstin': selectedBusinessGstin,
              }),
              child: const Text('Continue'),
            ),
          ],
        ),
      ),
    );
    periodController.dispose();
    if (selection == null) return;
    if (!mounted) return;
    final period = selection['period']!;
    final businessGstin = selection['businessGstin']!;
    if (!isValidGstin(businessGstin)) {
      throw const FormatException('Choose a valid business GSTIN.');
    }
    if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(period)) {
      throw const FormatException('Enter the period as YYYY-MM.');
    }

    final draft = _draft();
    final portalRows = (draft['gst2bRecords'] as List).cast<Map>();
    final previousPeriodRows = portalRows.where((row) {
      final rowBusinessGstin =
          '${row['businessGstin'] ?? (data['business'] as Map?)?['gstin'] ?? ''}';
      return (row['statementType'] ?? 'GSTR-2B') == statementType &&
          row['statementPeriod'] == period &&
          rowBusinessGstin.toUpperCase() == businessGstin;
    }).length;
    if (previousPeriodRows > 0) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Replace $statementType $period?'),
          content: Text(
            '$previousPeriodRows saved rows belong to $businessGstin for this period. Replace them with this import so an older statement version is not mixed into the current totals?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep existing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Replace period'),
            ),
          ],
        ),
      );
      if (!mounted || replace != true) return;
      portalRows.removeWhere((row) {
        final rowBusinessGstin =
            '${row['businessGstin'] ?? (data['business'] as Map?)?['gstin'] ?? ''}';
        return (row['statementType'] ?? 'GSTR-2B') == statementType &&
            row['statementPeriod'] == period &&
            rowBusinessGstin.toUpperCase() == businessGstin;
      });
    }
    final existingKeys = portalRows.map(_gstr2bRecordKey).toSet();
    var imported = 0;
    var skipped = 0;
    for (final cells in rows.skip(1)) {
      final mapped = mapImportRow(
        cells: cells,
        fieldAliases: fieldAliases,
        mapping: mapping,
      );
      String value(String field) => (fieldAliases[field] ?? const <String>[])
          .map((alias) => mapped[alias] ?? '')
          .firstWhere((item) => item.trim().isNotEmpty, orElse: () => '')
          .trim();

      final supplierGstin = value('supplierGstin').toUpperCase();
      final number = value('documentNumber');
      final date = normalizeGstrDocumentDate(value('documentDate'));
      final taxable = _parseImportedAmount(value('taxable'));
      if (!isValidGstin(supplierGstin) ||
          number.isEmpty ||
          date == null ||
          taxable == null) {
        skipped++;
        continue;
      }
      final row = <String, dynamic>{
        'id': _id(),
        'statementType': statementType,
        'statementPeriod': period,
        'businessGstin': businessGstin,
        'supplierGstin': supplierGstin,
        'supplierName': value('name'),
        'documentNumber': number,
        'documentDate': date,
        'documentType': value('documentType').isEmpty
            ? 'Invoice'
            : value('documentType'),
        'taxable': taxable,
        'igst': _parseImportedAmount(value('igst')) ?? 0.0,
        'cgst': _parseImportedAmount(value('cgst')) ?? 0.0,
        'sgst': _parseImportedAmount(value('sgst')) ?? 0.0,
        'cess': _parseImportedAmount(value('cess')) ?? 0.0,
        'importedAt': DateTime.now().toIso8601String(),
      };
      final key = _gstr2bRecordKey(row);
      if (!existingKeys.add(key)) {
        skipped++;
        continue;
      }
      portalRows.insert(0, row);
      imported++;
    }
    if (imported == 0) {
      _notice(
        'No $statementType rows were imported. Check the required columns and GSTINs. $skipped rows skipped.',
      );
      return;
    }
    await _commit(
      draft,
      action: '$statementType statement imported',
      detail:
          '$businessGstin · $period · $imported documents · $skipped skipped${previousPeriodRows > 0 ? ' · replaced $previousPeriodRows previous rows' : ''}',
    );
    _notice(
      'Imported $imported $statementType documents for $businessGstin · $period. Skipped $skipped invalid or duplicate rows.',
    );
  }

  String _gstr2bRecordKey(Map row) => [
    '${row['statementType'] ?? 'GSTR-2B'}',
    '${row['statementPeriod'] ?? ''}',
    '${row['businessGstin'] ?? ''}'.toUpperCase(),
    '${row['supplierGstin'] ?? ''}'.toUpperCase(),
    '${row['documentType'] ?? 'Invoice'}'.toLowerCase(),
    '${row['documentNumber'] ?? ''}'.toUpperCase().replaceAll(
      RegExp(r'[^A-Z0-9]'),
      '',
    ),
    normalizeGstrDocumentDate(row['documentDate']) ?? '',
  ].join('|');

  double? _parseImportedAmount(String value) {
    final normalized = value
        .trim()
        .replaceAll(',', '')
        .replaceAll('₹', '')
        .replaceAll('INR', '')
        .trim();
    if (normalized.isEmpty) return null;
    final parsed = double.tryParse(normalized);
    return parsed != null && parsed.isFinite ? parsed : null;
  }

  Future<void> _importTallyVoucherHistory(
    File file,
    String type, {
    String? sourceOverride,
  }) async {
    final kind = switch (type) {
      'Tally sales history' => 'Sales',
      'Tally purchase history' => 'Purchases',
      'Tally receipts history' => 'Receipts',
      'Tally payments history' => 'Payments',
      'Tally journals history' => 'Journals',
      'Tally credit note history' => 'Credit notes',
      'Tally debit note history' => 'Debit notes',
      'Tally physical stock history' => 'Physical Stock',
      'Tally stock journal history' => 'Stock Journal',
      'Tally other voucher history' => 'Other vouchers',
      _ => throw const FormatException('Choose a Tally voucher type.'),
    };
    final parseResult = parseTallyVouchersWithDiagnostics(
      sourceOverride ?? await file.readAsString(),
      kind: kind,
    );
    final vouchers = parseResult.vouchers;
    if (vouchers.isEmpty && parseResult.rejectedVoucherCount > 0) {
      throw FormatException(
        'Found ${parseResult.matchingVoucherCount} matching Tally $kind vouchers, but none could be imported. Check for missing dates or numbers, missing parties or items, and unbalanced journals.',
      );
    }
    var postJournals = false;
    var journalAccountTypes = <String, String>{};
    if (kind == 'Journals' && vouchers.isNotEmpty) {
      final mode = await _chooseJournalImportMode();
      if (mode == null) return;
      postJournals = mode;
      if (postJournals) {
        final accounts = <String>{
          for (final voucher in vouchers)
            for (final entry
                in (voucher['entries'] as List? ?? const []).whereType<Map>())
              '${entry['account'] ?? ''}'.trim(),
        };
        accounts.removeWhere((account) => account.isEmpty);
        final selectedTypes = await _chooseImportedAccountTypes(accounts);
        if (selectedTypes == null) return;
        journalAccountTypes = selectedTypes;
      }
    }
    final kindExplanation = switch (kind) {
      'Receipts' || 'Payments' => 'Tally bill references are linked only to one matching same-contact imported invoice. Unmatched and on-account amounts stay flagged for review; live invoice balances and journals are unchanged.',
      'Journals' =>
        postJournals
            ? 'Balanced journal vouchers will be posted to accounting using the account types you selected. This changes financial reports but does not change stock, invoices, or contact balances.'
            : 'Journal vouchers remain unposted history and are excluded from current accounting reports.',
      'Credit notes' || 'Debit notes' => 'Notes are archived as history. Stock, balances, and accounting are not changed.',
      'Physical Stock' => 'Physical stock counts are archived for a separate, controlled replay after Tally sales, purchases, settlements, and returns.',
      'Stock Journal' => 'Stock Journals are archived for a separate, controlled replay after invoices, settlements, returns, and any physical stock counts. Only explicit transfers with matching quantity and value are supported; total stock and accounting remain unchanged.',
      'Other vouchers' =>
        'Other voucher types are saved as summary history only.',
      _ => 'Voucher history is saved for reference. Opening balances, payment settlement, stock, and accounting entries are not replayed.',
    };
    final assessment = assessTallyVoucherImport(
      data: data,
      vouchers: vouchers,
      kind: kind,
      postJournals: postJournals,
    );
    final observedDateRange = assessment.fromDate == null
        ? 'No valid dates were found.'
        : assessment.fromDate == assessment.throughDate
        ? 'Observed date: ${assessment.fromDate}.'
        : 'Observed dates: ${assessment.fromDate} to ${assessment.throughDate}.';
    final parseNotes = <String>[
      'The XML contains ${parseResult.sourceVoucherCount} voucher records; ${parseResult.matchingVoucherCount} match this type, ${vouchers.length} were parsed, and ${parseResult.ignoredVoucherCount} other types were ignored.',
      if (parseResult.cancelledVoucherCount > 0)
        'Excluded ${parseResult.cancelledVoucherCount} cancelled or deleted vouchers.',
      if (parseResult.rejectedVoucherCount > 0)
        'Rejected ${parseResult.rejectedVoucherCount} matching vouchers: ${parseResult.missingDateCount} missing/invalid date, ${parseResult.missingNumberCount} missing number, ${parseResult.missingPartyCount} missing party, ${parseResult.invalidJournalCount} invalid/unbalanced journal, ${parseResult.invalidPaymentCount} invalid payment, ${parseResult.missingInventoryCount} with no usable inventory lines.',
      if (parseResult.skippedInventoryLineCount > 0)
        'Skipped ${parseResult.skippedInventoryLineCount} unusable inventory lines within otherwise parsed vouchers.',
    ];
    final sourceControlCheck = await _collectTallyVoucherSourceControl(
      kind: kind,
      vouchers: vouchers,
      assessment: assessment,
      rejectedVoucherCount: parseResult.rejectedVoucherCount,
      unusableInventoryLineCount: parseResult.skippedInventoryLineCount,
    );
    if (sourceControlCheck == null) return;
    if (vouchers.isEmpty && sourceControlCheck.status == 'not supplied') {
      _notice(
        'No active $kind vouchers were imported. Enter the exact Day Book period and its active voucher count and amount to save a reconciliation check.',
      );
      return;
    }
    final sourceControlExplanation = switch (sourceControlCheck.status) {
      'matched' =>
        'Entered Tally Day Book controls match ${sourceControlCheck.importedVoucherCount} imported vouchers and ${_money(sourceControlCheck.importedAmount ?? 0)} for ${sourceControlCheck.periodFrom} to ${sourceControlCheck.periodThrough}. This is a control-total comparison, not proof of complete coverage or aligned opening balances.',
      'mismatch' =>
        'Tally Day Book controls do not fully match: count ${sourceControlCheck.sourceVoucherCount} expected / ${sourceControlCheck.importedVoucherCount} imported; amount ${_money(sourceControlCheck.sourceAmount ?? 0)} expected / ${_money(sourceControlCheck.importedAmount ?? 0)} imported; ${sourceControlCheck.outOfRangeVoucherCount} outside the entered period; ${sourceControlCheck.rejectedVoucherCount} rejected vouchers; ${sourceControlCheck.unusableInventoryLineCount} unusable inventory lines; ${sourceControlCheck.duplicateSourceVoucherCount} duplicate source vouchers. Review the export before relying on it.',
      _ => 'No Day Book control totals were entered. Source coverage remains unverified.',
    };
    final assessmentExplanation = [
      kindExplanation,
      '$observedDateRange ${assessment.voucherCount} parsed vouchers total ${_money(assessment.amountTotal)}.',
      sourceControlExplanation,
      ...parseNotes,
      'Potential duplicates to skip: ${assessment.duplicateCount}. Unmatched or ambiguous parties: ${assessment.unmatchedContactCount}. Unmatched or ambiguous product lines: ${assessment.unmatchedProductLineCount}.',
      if (assessment.unresolvedBillReferenceCount > 0)
        'Bill references not currently matched to one imported invoice: ${assessment.unresolvedBillReferenceCount}.',
      '${assessment.coverageStatus}. Compare the observed dates, voucher count, and source amount with the Tally Day Book; the XML does not prove that its export period is complete.',
    ].join('\n\n');
    if (!await _confirmImport(
      title: 'Import Tally $kind',
      sourceRows: parseResult.matchingVoucherCount,
      explanation: assessmentExplanation,
      controlOnly: vouchers.isEmpty,
    )) {
      return;
    }
    final result = mergeTallyVoucherHistory(
      data,
      vouchers: vouchers,
      kind: kind,
      actor: '${currentUser['username'] ?? 'Owner'}',
      createId: _id,
      postJournals: postJournals,
      journalAccountTypes: journalAccountTypes,
      sourceControlCheck: sourceControlCheck,
    );
    if (result.imported > 0 || sourceControlCheck.status != 'not supplied') {
      await _commit(
        result.data,
        action: result.imported == 0
            ? 'Tally zero-voucher control recorded'
            : postJournals
            ? 'Tally journal vouchers posted'
            : 'Tally voucher history imported',
        detail:
            '${result.imported} $kind vouchers · ${result.skipped} duplicates rejected at merge · ${parseResult.rejectedVoucherCount} rejected during parsing · ${parseResult.cancelledVoucherCount} cancelled/deleted excluded · batch ${result.batchId} · ${assessment.fromDate ?? 'no dates'} to ${assessment.throughDate ?? 'no dates'} · source ${_money(assessment.amountTotal)} · Day Book control ${sourceControlCheck.status}',
      );
    }
    final explanation = switch (kind) {
      'Receipts' || 'Payments' => 'Exact Tally bill references were linked in source history where a unique same-contact invoice matched; live invoice balances and journal postings were not changed.',
      'Journals' =>
        postJournals
            ? 'Balanced journals were posted to accounting; stock, invoices, and contact balances were not changed.'
            : 'Imported journal lines are unposted history and are excluded from current financial balances.',
      'Credit notes' || 'Debit notes' => 'Imported notes are archived history and do not change current stock, balances, or accounting.',
      'Physical Stock' => 'Physical stock counts are archived and can be posted later after replaying the matched invoices, settlements, and returns.',
      'Stock Journal' => 'Explicit, value-neutral godown transfers can be verified later after invoices, settlements, returns, and physical counts. Other Stock Journal shapes remain archived with a replay blocker.',
      'Other vouchers' => 'Other voucher types are stored as summary history only; stock, balances, and accounting are unchanged.',
      _ => 'Opening balances, payment settlement, stock, and accounting entries were not replayed.',
    };
    _notice(
      result.imported == 0
          ? sourceControlCheck.matches
                ? 'Recorded a matched zero-voucher $kind control batch for ${sourceControlCheck.periodFrom} to ${sourceControlCheck.periodThrough}. It is source-check evidence only and does not prove full export coverage.'
                : 'Recorded a zero-voucher $kind control mismatch for ${sourceControlCheck.periodFrom} to ${sourceControlCheck.periodThrough}. Review the source count and amount before relying on this import.'
          : '${postJournals ? 'Posted' : 'Imported'} ${result.imported} ${postJournals ? '' : 'historical '}$kind vouchers. $explanation Skipped ${result.skipped} duplicate or invalid rows and ${parseResult.rejectedVoucherCount} matching source vouchers during parsing.',
    );
  }

  Future<void> _replayTallyInvoiceHistory() async {
    if (!_can('settings') || !_can('import')) {
      _notice('Your account cannot post historical Tally transactions.');
      return;
    }
    final periods = tallyInvoiceReplayPeriods(data);
    if (periods.isEmpty) {
      _notice(
        'Import Sales and Purchases from Tally XML with matching Day Book controls first.',
      );
      return;
    }
    final business = data['business'] as Map? ?? const {};
    final registrations = gstRegistrationsForBusiness(business);
    var selectedPeriod = periods.first;
    var selectedGstin = '';
    var openingBalancesConfirmed = false;
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final openingAsOf = DateTime.parse(selectedPeriod.from)
              .subtract(const Duration(days: 1))
              .toIso8601String()
              .substring(0, 10);
          final plan = prepareTallyInvoiceReplay(
            source: data,
            period: selectedPeriod,
            openingAsOf: openingAsOf,
            openingBalancesConfirmed: openingBalancesConfirmed,
            actor: '${currentUser['username'] ?? 'Owner'}',
            businessGstin: selectedGstin,
          );
          return AlertDialog(
            title: const Text('Post reconciled Tally history'),
            content: SizedBox(
              width: 540,
              height: 470,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'This posts archived Tally sales and purchases into live stock, customer and supplier balances, and accounting. The selected period must have matched Day Book controls for every voucher type. Receipts, payments, and returns can be replayed afterward; journals and other vouchers must be zero for now.',
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<TallyInvoiceReplayPeriod>(
                      initialValue: selectedPeriod,
                      decoration: const InputDecoration(
                        labelText: 'Reconciled period',
                      ),
                      items: periods
                          .map(
                            (period) => DropdownMenuItem(
                              value: period,
                              child: Text(period.label),
                            ),
                          )
                          .toList(),
                      onChanged: (period) {
                        if (period == null) return;
                        refresh(() {
                          selectedPeriod = period;
                          openingBalancesConfirmed = false;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    if (registrations.isNotEmpty)
                      DropdownButtonFormField<String>(
                        initialValue: selectedGstin,
                        decoration: const InputDecoration(
                          labelText: 'GST registration used for replay',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('Use primary business registration'),
                          ),
                          ...registrations.map(
                            (registration) => DropdownMenuItem(
                              value: '${registration['gstin']}',
                              child: Text(
                                '${registration['name']} · ${registration['gstin']}',
                              ),
                            ),
                          ),
                        ],
                        onChanged: (gstin) =>
                            refresh(() => selectedGstin = gstin ?? ''),
                      ),
                    const SizedBox(height: 12),
                    Text(
                      'Opening positions date: $openingAsOf',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: openingBalancesConfirmed,
                      onChanged: (value) => refresh(
                        () => openingBalancesConfirmed = value == true,
                      ),
                      title: const Text(
                        'I confirm stock quantities, average costs, customer balances, and supplier balances match Tally on this date.',
                      ),
                      subtitle: const Text(
                        'The app will date the saved opening stock and balance entries to this cutoff before it posts the imported invoices.',
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                    const SizedBox(height: 8),
                    if (plan.canReplay) ...[
                      Text(
                        '${plan.salesCount} sales · ${_money(plan.salesAmount)}',
                      ),
                      Text(
                        '${plan.purchaseCount} purchases · ${_money(plan.purchaseAmount)}',
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Invoice totals and tax splits matched locally. Journals and unsupported voucher types must be zero. Physical Stock counts can be posted later, after settlements and returns. This invoice replay can run only once. Create an encrypted backup before continuing.',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ] else ...[
                      const Text(
                        'Replay is blocked until these checks pass:',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      for (final blocker in plan.blockers)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Text('• $blocker'),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: plan.canReplay
                    ? () => Navigator.pop(ctx, true)
                    : null,
                child: const Text('Replay and post'),
              ),
            ],
          );
        },
      ),
    );
    if (approved != true) return;
    final selectedPeriodNow = selectedPeriod;
    final openingAsOf = DateTime.parse(selectedPeriodNow.from)
        .subtract(const Duration(days: 1))
        .toIso8601String()
        .substring(0, 10);
    final plan = prepareTallyInvoiceReplay(
      source: data,
      period: selectedPeriodNow,
      openingAsOf: openingAsOf,
      openingBalancesConfirmed: true,
      actor: '${currentUser['username'] ?? 'Owner'}',
      businessGstin: selectedGstin,
    );
    if (!plan.canReplay) {
      _notice(
        'Replay was stopped because the books changed. ${plan.blockers.join(' ')}',
      );
      return;
    }
    await _commit(
      plan.data!,
      action: 'Tally historical invoices replayed',
      detail:
          '${plan.salesCount} sales and ${plan.purchaseCount} purchases · ${plan.period.label} · opening positions as of ${plan.openingAsOf}',
    );
    _notice(
      'Posted ${plan.salesCount} sales and ${plan.purchaseCount} purchases for ${plan.period.label}. Stock, balances, and accounting were updated from the confirmed ${plan.openingAsOf} opening positions.',
    );
  }

  Future<void> _replayTallySettlementHistory() async {
    if (!_can('settings') || !_can('import')) {
      _notice('Your account cannot post historical Tally settlements.');
      return;
    }
    final periods = tallySettlementReplayPeriods(data);
    if (periods.isEmpty) {
      _notice(
        'Replay Tally invoices first, then import matched Receipts and Payments controls for that same period.',
      );
      return;
    }
    var selectedPeriod = periods.first;
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final plan = prepareTallySettlementReplay(
            source: data,
            period: selectedPeriod,
            actor: '${currentUser['username'] ?? 'Owner'}',
          );
          return AlertDialog(
            title: const Text('Post reconciled Tally settlements'),
            content: SizedBox(
              width: 540,
              height: 450,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'This posts Tally receipts and payments into live invoice dues and the cash/bank ledger. Each Against Ref must match one replayed Tally invoice for the same contact. Tally on-account amounts remain customer or supplier advances. Reconciled credit and debit notes may be replayed afterward.',
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<TallyInvoiceReplayPeriod>(
                      initialValue: selectedPeriod,
                      decoration: const InputDecoration(
                        labelText: 'Replayed invoice period',
                      ),
                      items: periods
                          .map(
                            (period) => DropdownMenuItem(
                              value: period,
                              child: Text(period.label),
                            ),
                          )
                          .toList(),
                      onChanged: (period) {
                        if (period == null) return;
                        refresh(() => selectedPeriod = period);
                      },
                    ),
                    const SizedBox(height: 14),
                    if (plan.canReplay) ...[
                      Text(
                        '${plan.receiptCount} receipts · ${_money(plan.receivedAmount)} received',
                      ),
                      Text(
                        '${plan.paymentCount} payments · ${_money(plan.paidAmount)} paid',
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'The entire period was simulated locally. Invoice dues, payment records, and accounting journals will be saved together. Create an encrypted backup before continuing.',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ] else ...[
                      const Text(
                        'Replay is blocked until these checks pass:',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      for (final blocker in plan.blockers)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Text('• $blocker'),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: plan.canReplay
                    ? () => Navigator.pop(ctx, true)
                    : null,
                child: const Text('Replay and post'),
              ),
            ],
          );
        },
      ),
    );
    if (approved != true) return;
    final selectedPeriodNow = selectedPeriod;
    final plan = prepareTallySettlementReplay(
      source: data,
      period: selectedPeriodNow,
      actor: '${currentUser['username'] ?? 'Owner'}',
    );
    if (!plan.canReplay) {
      _notice(
        'Settlement replay was stopped because the books changed. ${plan.blockers.join(' ')}',
      );
      return;
    }
    await _commit(
      plan.data!,
      action: 'Tally historical settlements replayed',
      detail:
          '${plan.receiptCount} receipts and ${plan.paymentCount} payments · ${plan.period.label}',
    );
    _notice(
      'Posted ${plan.receiptCount} receipts and ${plan.paymentCount} payments for ${plan.period.label}. Invoice balances and cash/bank accounting were updated.',
    );
  }

  Future<void> _replayTallyReturnsHistory() async {
    if (!_can('settings') || !_can('import')) {
      _notice('Your account cannot post historical Tally returns.');
      return;
    }
    final periods = tallyReturnReplayPeriods(data);
    if (periods.isEmpty) {
      _notice(
        'Replay Tally invoices and settlements first, then import matched Credit notes and Debit notes controls for that period.',
      );
      return;
    }
    var selectedPeriod = periods.first;
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final plan = prepareTallyReturnReplay(
            source: data,
            period: selectedPeriod,
            actor: '${currentUser['username'] ?? 'Owner'}',
          );
          return AlertDialog(
            title: const Text('Post reconciled Tally returns'),
            content: SizedBox(
              width: 540,
              height: 470,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'This posts Tally credit and debit notes as live sales and purchase returns. Each note must match one replayed invoice, its product quantities, and GST totals. For accurate weighted-average cost, the note must come after all later stock movements for its products.',
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<TallyInvoiceReplayPeriod>(
                      initialValue: selectedPeriod,
                      decoration: const InputDecoration(
                        labelText: 'Replayed invoice period',
                      ),
                      items: periods
                          .map(
                            (period) => DropdownMenuItem(
                              value: period,
                              child: Text(period.label),
                            ),
                          )
                          .toList(),
                      onChanged: (period) {
                        if (period == null) return;
                        refresh(() => selectedPeriod = period);
                      },
                    ),
                    const SizedBox(height: 14),
                    if (plan.canReplay) ...[
                      Text(
                        '${plan.creditNoteCount} credit notes · ${_money(plan.creditAmount)}',
                      ),
                      Text(
                        '${plan.debitNoteCount} debit notes · ${_money(plan.debitAmount)}',
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'The full period was simulated locally. Returns, invoice balances, inventory movements, journals, and audit records will be committed together. Create an encrypted backup before continuing.',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ] else ...[
                      const Text(
                        'Replay is blocked until these checks pass:',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      for (final blocker in plan.blockers)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Text('• $blocker'),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: plan.canReplay
                    ? () => Navigator.pop(ctx, true)
                    : null,
                child: const Text('Replay and post'),
              ),
            ],
          );
        },
      ),
    );
    if (approved != true) return;
    final selectedPeriodNow = selectedPeriod;
    final plan = prepareTallyReturnReplay(
      source: data,
      period: selectedPeriodNow,
      actor: '${currentUser['username'] ?? 'Owner'}',
    );
    if (!plan.canReplay) {
      _notice(
        'Return replay was stopped because the books changed. ${plan.blockers.join(' ')}',
      );
      return;
    }
    await _commit(
      plan.data!,
      action: 'Tally historical returns replayed',
      detail:
          '${plan.creditNoteCount} credit notes and ${plan.debitNoteCount} debit notes · ${plan.period.label}',
    );
    _notice(
      'Posted ${plan.creditNoteCount} credit notes and ${plan.debitNoteCount} debit notes for ${plan.period.label}. Inventory, invoice balances, and accounting were updated.',
    );
  }

  Future<void> _replayTallyStockHistory() async {
    if (!_can('settings') || !_can('import')) {
      _notice('Your account cannot post historical Tally stock counts.');
      return;
    }
    final periods = tallyStockReplayPeriods(data);
    if (periods.isEmpty) {
      _notice(
        'Import a Tally Physical Stock XML file with matching Day Book controls first.',
      );
      return;
    }
    var selectedPeriod = periods.first;
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final plan = prepareTallyStockReplay(
            source: data,
            period: selectedPeriod,
            actor: '${currentUser['username'] ?? 'Owner'}',
          );
          return AlertDialog(
            title: const Text('Post Tally physical stock counts'),
            content: SizedBox(
              width: 540,
              height: 480,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Replay requires matched sales, purchases, receipts, payments, credit notes, and debit notes for the same period. Counts update total stock using the saved average cost and post the value difference to Inventory adjustment. Godown or batch counts and counts before later stock movements are blocked because this workspace tracks one total stock figure per product.',
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<TallyInvoiceReplayPeriod>(
                      initialValue: selectedPeriod,
                      decoration: const InputDecoration(
                        labelText: 'Tally control period',
                      ),
                      items: periods
                          .map(
                            (period) => DropdownMenuItem(
                              value: period,
                              child: Text(period.label),
                            ),
                          )
                          .toList(),
                      onChanged: (period) {
                        if (period != null) {
                          refresh(() => selectedPeriod = period);
                        }
                      },
                    ),
                    const SizedBox(height: 14),
                    if (plan.canReplay) ...[
                      Text('${plan.voucherCount} Physical Stock vouchers'),
                      Text('${plan.productCount} product counts'),
                      Text(
                        'Inventory increase: ₹${plan.valueIncrease.toStringAsFixed(2)}',
                      ),
                      Text(
                        'Inventory decrease: ₹${plan.valueDecrease.toStringAsFixed(2)}',
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Create an encrypted backup before continuing. The preview does not save changes.',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ] else ...[
                      const Text(
                        'Replay is blocked until these checks pass:',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      for (final blocker in plan.blockers)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Text('• $blocker'),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: plan.canReplay
                    ? () => Navigator.pop(ctx, true)
                    : null,
                child: const Text('Replay stock counts'),
              ),
            ],
          );
        },
      ),
    );
    if (approved != true) return;
    final plan = prepareTallyStockReplay(
      source: data,
      period: selectedPeriod,
      actor: '${currentUser['username'] ?? 'Owner'}',
    );
    if (!plan.canReplay) {
      _notice(
        'Replay stopped because the books changed. ${plan.blockers.join(' ')}',
      );
      return;
    }
    await _commit(
      plan.data!,
      action: 'Tally physical stock replayed',
      detail:
          '${plan.voucherCount} vouchers · ${plan.productCount} product counts · increase ₹${plan.valueIncrease.toStringAsFixed(2)} · decrease ₹${plan.valueDecrease.toStringAsFixed(2)}',
    );
    _notice(
      'Posted ${plan.voucherCount} Tally Physical Stock vouchers for ${selectedPeriod.label}.',
    );
  }

  Future<void> _replayTallyStockJournalHistory() async {
    if (!_can('settings') || !_can('import')) {
      _notice('Your account cannot verify historical Tally stock transfers.');
      return;
    }
    final periods = tallyStockJournalReplayPeriods(data);
    if (periods.isEmpty) {
      _notice(
        'Import a Tally Stock Journal XML file with matching Day Book controls first.',
      );
      return;
    }
    var selectedPeriod = periods.first;
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final plan = prepareTallyStockJournalReplay(
            source: data,
            period: selectedPeriod,
            actor: '${currentUser['username'] ?? 'Owner'}',
          );
          return AlertDialog(
            title: const Text('Verify Tally stock transfers'),
            content: SizedBox(
              width: 540,
              height: 480,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Replay requires matched Tally invoices, settlements, returns, and any imported Physical Stock counts for the same period. Only transfer lines with a mapped product, distinct source and destination godowns, matching quantity × rate = value, and no extra costs or accounting entries are accepted. This workspace tracks total stock rather than godowns, so a verified transfer changes neither total stock nor accounting.',
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<TallyInvoiceReplayPeriod>(
                      initialValue: selectedPeriod,
                      decoration: const InputDecoration(
                        labelText: 'Tally control period',
                      ),
                      items: periods
                          .map(
                            (period) => DropdownMenuItem(
                              value: period,
                              child: Text(period.label),
                            ),
                          )
                          .toList(),
                      onChanged: (period) {
                        if (period != null) {
                          refresh(() => selectedPeriod = period);
                        }
                      },
                    ),
                    const SizedBox(height: 14),
                    if (plan.canReplay) ...[
                      Text('${plan.voucherCount} Stock Journal vouchers'),
                      Text(
                        '${plan.transferLineCount} transfer lines across ${plan.productCount} products',
                      ),
                      Text(
                        'Transfer value checked: ₹${plan.transferValue.toStringAsFixed(2)}',
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Create an encrypted backup before continuing. The preview does not save changes.',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ] else ...[
                      const Text(
                        'Replay is blocked until these checks pass:',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      for (final blocker in plan.blockers)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Text('• $blocker'),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: plan.canReplay
                    ? () => Navigator.pop(ctx, true)
                    : null,
                child: const Text('Verify and replay transfers'),
              ),
            ],
          );
        },
      ),
    );
    if (approved != true) return;
    final plan = prepareTallyStockJournalReplay(
      source: data,
      period: selectedPeriod,
      actor: '${currentUser['username'] ?? 'Owner'}',
    );
    if (!plan.canReplay) {
      _notice(
        'Replay stopped because the books changed. ${plan.blockers.join(' ')}',
      );
      return;
    }
    await _commit(
      plan.data!,
      action: 'Tally Stock Journal transfers verified',
      detail:
          '${plan.voucherCount} vouchers · ${plan.transferLineCount} transfer lines · ${plan.productCount} products · ₹${plan.transferValue.toStringAsFixed(2)} verified · total stock and accounting unchanged',
    );
    _notice(
      'Verified ${plan.voucherCount} Tally Stock Journal vouchers for ${selectedPeriod.label}. Total stock and accounting were unchanged.',
    );
  }

  Future<void> _manageBankReconciliation() async {
    if (!_can('settings') || !_can('payments')) {
      _notice('Your account cannot reconcile bank statements.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final rows =
              (data['bankStatementRows'] as List? ?? const [])
                  .whereType<Map>()
                  .toList()
                ..sort(
                  (left, right) => '${right['date'] ?? ''}'.compareTo(
                    '${left['date'] ?? ''}',
                  ),
                );
          final reconciledCount = rows
              .where((row) => row['status'] == 'Reconciled')
              .length;
          return AlertDialog(
            title: const Text('Bank statement reconciliation'),
            content: SizedBox(
              width: 680,
              height: 520,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$reconciledCount reconciled · ${rows.length - reconciledCount} unmatched · using the Bank ledger',
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Import a bank CSV or Excel statement. Aangan suggests existing Bank ledger entries by amount and date; it never confirms a match automatically.',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: rows.isEmpty
                        ? const Center(
                            child: Text(
                              'No bank statement lines imported yet.',
                            ),
                          )
                        : ListView.separated(
                            itemCount: rows.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final row = rows[index];
                              final amount = _number(row['amount']);
                              final isReconciled =
                                  row['status'] == 'Reconciled';
                              final reference = '${row['reference'] ?? ''}'
                                  .trim();
                              return ListTile(
                                dense: true,
                                title: Text(
                                  '${row['date']} · ${row['description']}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  '${reference.isEmpty ? 'No reference' : reference} · ${row['sourceName'] ?? 'Statement'}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: SizedBox(
                                  width: 136,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          '${amount < 0 ? '−' : '+'}${_money(amount.abs())}',
                                          textAlign: TextAlign.end,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Icon(
                                        isReconciled
                                            ? Icons.check_circle_outline
                                            : Icons.chevron_right,
                                        color: isReconciled ? green : muted,
                                        size: 18,
                                      ),
                                    ],
                                  ),
                                ),
                                onTap: () async {
                                  await _reviewBankStatementRow(row);
                                  if (mounted) refresh(() {});
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton.icon(
                onPressed: () async {
                  await _importBankStatement();
                  if (mounted) refresh(() {});
                },
                icon: const Icon(Icons.upload_file_outlined),
                label: const Text('Import statement'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _importBankStatement() async {
    if (!_can('settings') || !_can('payments')) {
      _notice('Your account cannot import bank statements.');
      return;
    }
    try {
      final files = await openFiles(
        acceptedTypeGroups: [
          XTypeGroup(
            label: 'Bank statement',
            extensions: const ['csv', 'xlsx', 'xls'],
          ),
        ],
      );
      if (!mounted) return;
      if (files.isEmpty) return;
      final file = files.first;
      final extension = file.name.split('.').last.toLowerCase();
      final rows = switch (extension) {
        'csv' => _parseCsv(await file.readAsString()),
        'xlsx' || 'xls' => parseExcelRows(await file.readAsBytes()),
        _ => throw const FormatException(
          'Choose a CSV or Excel bank statement.',
        ),
      };
      if (rows.length < 2) {
        throw const FormatException(
          'The bank statement needs a header and at least one transaction.',
        );
      }
      const aliases = <String, List<String>>{
        'date': ['date', 'transactiondate', 'valuedate', 'postingdate'],
        'description': [
          'description',
          'narration',
          'details',
          'particulars',
          'transactiondetails',
          'remarks',
        ],
        'reference': [
          'reference',
          'referenceno',
          'transactionid',
          'utr',
          'chequeno',
          'instrumentnumber',
        ],
        'amount': ['amount', 'transactionamount', 'netamount'],
        'debit': ['debit', 'withdrawal', 'withdrawalamount', 'dr'],
        'credit': ['credit', 'deposit', 'depositamount', 'cr'],
        'balance': ['balance', 'runningbalance', 'closingbalance'],
      };
      final headers = rows.first.map(_normalHeader).toList();
      final mapping = await _chooseImportColumns(
        rows.first,
        headers,
        aliases,
        requiredField: 'date',
        requiredFields: const {'description'},
      );
      if (!mounted) return;
      if (mapping == null) return;
      if (!mapping.containsKey('amount') &&
          !mapping.containsKey('debit') &&
          !mapping.containsKey('credit')) {
        throw const FormatException(
          'Map an Amount column or a Debit/Credit column to import transactions.',
        );
      }
      String cell(List<String> row, String field) {
        final index = mapping[field];
        return index == null || index >= row.length ? '' : row[index].trim();
      }

      final sourceRows = <Map<String, dynamic>>[
        for (final row in rows.skip(1))
          if (row.any((value) => value.trim().isNotEmpty))
            {
              'date': cell(row, 'date'),
              'description': cell(row, 'description'),
              'reference': cell(row, 'reference'),
              'amount': cell(row, 'amount'),
              'debit': cell(row, 'debit'),
              'credit': cell(row, 'credit'),
              'balance': cell(row, 'balance'),
            },
      ];
      final batchId = _id();
      BankStatementImportPlan makePlan() => prepareBankStatementImport(
        source: data,
        rows: sourceRows,
        batchId: batchId,
        sourceName: file.name,
        actor: '${currentUser['username'] ?? 'Owner'}',
        createId: _id,
      );
      final preview = makePlan();
      if (!preview.canImport) {
        _notice(
          [
            ...preview.blockers,
            '${preview.duplicateCount} duplicate rows',
            '${preview.rejectedCount} invalid rows',
          ].join(' '),
        );
        return;
      }
      if (!mounted) return;
      final approved = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Import bank statement?'),
          content: Text(
            '${preview.importedCount} valid rows will be added to the Bank reconciliation workspace. ${preview.duplicateCount} duplicates and ${preview.rejectedCount} invalid rows will be skipped. No accounting entry will be posted until you match or classify a row.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Import rows'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (approved != true) return;
      final plan = makePlan();
      if (!plan.canImport) {
        _notice(
          'Import stopped because the workspace changed. ${plan.blockers.join(' ')}',
        );
        return;
      }
      await _commit(
        plan.data!,
        action: 'Bank statement imported',
        detail:
            '${plan.importedCount} rows from ${file.name} · ${plan.duplicateCount} duplicates · ${plan.rejectedCount} invalid',
      );
      _notice(
        'Imported ${plan.importedCount} bank statement rows. Review suggested matches before reconciling.',
      );
    } catch (error) {
      _notice('Could not import the bank statement. $error');
    }
  }

  Future<void> _reviewBankStatementRow(Map statementRow) async {
    if (statementRow['status'] == 'Reconciled') {
      final createdVoucher =
          '${statementRow['createdJournalId'] ?? ''}'.trim().isNotEmpty;
      final approved = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Undo bank reconciliation?'),
          content: Text(
            createdVoucher
                ? 'This removes the accounting voucher created from this bank statement line and returns the line to unmatched status.'
                : 'This clears the confirmed match and returns the statement line to unmatched status. The existing accounting voucher stays unchanged.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Undo reconciliation'),
            ),
          ],
        ),
      );
      if (!mounted || approved != true) return;
      try {
        final draft = unreconcileBankStatementRow(
          source: data,
          statementRowId: '${statementRow['id']}',
        );
        await _commit(
          draft,
          action: 'Bank statement reconciliation undone',
          detail: '${statementRow['date']} · ${statementRow['description']}',
        );
        _notice('Bank statement line returned to unmatched status.');
      } catch (error) {
        _notice('Could not undo this bank reconciliation. $error');
      }
      return;
    }
    final amount = _number(statementRow['amount']);
    final suggestions = suggestBankStatementMatches(
      data,
      statementRowId: '${statementRow['id']}',
    );
    if (suggestions.isNotEmpty) {
      var selectedIndex = 0;
      final choice = await showDialog<int>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, refresh) => AlertDialog(
            title: const Text('Suggested accounting matches'),
            content: SizedBox(
              width: 540,
              child: RadioGroup<int>(
                groupValue: selectedIndex,
                onChanged: (value) => refresh(() => selectedIndex = value ?? 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${statementRow['date']} · ${statementRow['description']} · ${_money(amount.abs())}',
                    ),
                    const SizedBox(height: 10),
                    for (var index = 0; index < suggestions.length; index++)
                      RadioListTile<int>(
                        value: index,
                        title: Text(suggestions[index].journalReference),
                        subtitle: Text(
                          '${suggestions[index].journalDate} · ${suggestions[index].confidence} · ${suggestions[index].daysApart} day(s) apart',
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, -1),
                child: const Text('Classify instead'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, selectedIndex),
                child: const Text('Confirm match'),
              ),
            ],
          ),
        ),
      );
      if (choice == null) return;
      if (choice >= 0 && choice < suggestions.length) {
        final match = suggestions[choice];
        try {
          final draft = reconcileBankStatementRow(
            source: data,
            statementRowId: '${statementRow['id']}',
            journalId: match.journalId,
            entryIndex: match.entryIndex,
            bankAccount: 'Bank',
            actor: '${currentUser['username'] ?? 'Owner'}',
          );
          await _commit(
            draft,
            action: 'Bank statement line reconciled',
            detail:
                '${statementRow['date']} · ${statementRow['description']} · ${match.journalReference}',
          );
          _notice('Bank statement line matched to ${match.journalReference}.');
        } catch (error) {
          _notice('Could not reconcile this bank line. $error');
        }
        return;
      }
    }
    await _postBankStatementCategory(statementRow);
  }

  Future<void> _postBankStatementCategory(Map statementRow) async {
    final amount = _number(statementRow['amount']);
    final accountType = amount > 0 ? 'Income' : 'Expense';
    final options =
        chartOfAccounts(data).entries
            .where((entry) => entry.value == accountType && entry.key != 'Bank')
            .map((entry) => entry.key)
            .toList()
          ..sort();
    if (options.isEmpty) {
      _notice(
        'Add a classified $accountType account in Chart of accounts first.',
      );
      return;
    }
    String? selectedAccount;
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text('Record bank ${amount > 0 ? 'income' : 'expense'}'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${statementRow['date']} · ${statementRow['description']} · ${_money(amount.abs())}',
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selectedAccount,
                  decoration: InputDecoration(
                    labelText: '$accountType account',
                  ),
                  items: options
                      .map(
                        (account) => DropdownMenuItem(
                          value: account,
                          child: Text(account),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => refresh(() => selectedAccount = value),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Use this for income or expenses such as bank interest or bank fees. For customer/supplier payments, record the payment through Aangan first and then match it here.',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: selectedAccount == null
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('Create journal'),
            ),
          ],
        ),
      ),
    );
    if (approved != true || selectedAccount == null) return;
    try {
      final draft = postBankStatementCategoryJournal(
        source: data,
        statementRowId: '${statementRow['id']}',
        categoryAccount: selectedAccount!,
        actor: '${currentUser['username'] ?? 'Owner'}',
        journalId: _id(),
      );
      await _commit(
        draft,
        action: 'Bank statement category journal posted',
        detail:
            '${statementRow['date']} · ${statementRow['description']} · ${selectedAccount!} · ${_money(amount.abs())}',
      );
      _notice('Recorded and reconciled the bank statement line.');
    } catch (error) {
      _notice('Could not post this bank statement line. $error');
    }
  }

  Future<void> _exportReport() async {
    if (!_can('export')) {
      _notice('Your account cannot export data.');
      return;
    }
    const options = <String, String>{
      'Products': 'products',
      'Customers': 'customers',
      'Suppliers': 'suppliers',
      'Sales': 'sales',
      'Purchases': 'purchases',
      'Payments': 'payments',
      'Expenses': 'expenses',
      'Returns': 'returns',
      'Stock history': 'stockMovements',
      'WhatsApp history': 'whatsappQueue',
      'Receivables report': 'receivables',
      'Payables report': 'payables',
      'Inventory valuation': 'inventoryReport',
      'Slow-moving inventory (60 days)': 'slowMovingProducts',
      'Sales by product': 'salesByProduct',
      'Purchases by product': 'purchasesByProduct',
      'Sales by customer': 'salesByCustomer',
      'Purchases by supplier': 'purchasesBySupplier',
      'Expenses by category': 'expensesByCategory',
      'Cost centre profit and loss': 'costCenterProfitAndLoss',
      'Cost centres': 'costCenters',
      'Cost categories': 'costCategories',
      'Budgets': 'budgets',
      'Budget variance': 'budgetVariance',
      'Scenarios': 'scenarios',
      'Scenario vouchers': 'scenarioVouchers',
      'Scenario comparison': 'scenarioComparison',
      'Interest calculations': 'interestCalculations',
      'Interest charges': 'interestCharges',
      'Ledger interest calculations': 'ledgerInterestCalculations',
      'Interest ledger charges': 'interestLedgerCharges',
      'Journal ledger': 'journalLedger',
      'Tally voucher history': 'tallyVoucherHistory',
      'Tally import control history': 'tallyImportControls',
      'Imported transaction history': 'importedHistory',
      'Trial balance': 'trialBalance',
      'Accounting integrity checks': 'accountingIntegrity',
      'Profit and loss': 'profitAndLoss',
      'Balance sheet': 'balanceSheet',
      'Cash movement': 'cashMovement',
      'Account ledger': 'accountLedger',
      'Business snapshot': 'businessSnapshot',
      'GST outward supplies (working)': 'gstOutwardRegister',
      'GST outward tax summary (working)': 'gst3bOutwardSummary',
      'GSTR-3B tax reconciliation workpaper (review only)': 'gstr3bWorkpapers',
      'GSTR-3B GSTN Offline Utility (.xlsm)': 'gstr3bOfflineUtility',
      'GSTR-1 section workpapers (review only)': 'gstr1Workpapers',
      'GSTR-1 Table 15 operator supplies (review)': 'gstr1EcoOperator',
      'GSTR-1 Offline Tool section CSVs (review)': 'gstr1OfflineCsv',
      'GST filing readiness checklist': 'gstReadiness',
      'GSTR-2A purchase reconciliation': 'gst2aReconciliation',
      'GSTR-2B purchase reconciliation': 'gst2bReconciliation',
    };
    const dateFilteredKinds = <String>{
      'sales',
      'purchases',
      'payments',
      'expenses',
      'returns',
      'bankStatementRows',
      'stockMovements',
      'whatsappQueue',
      'scenarioVouchers',
      'receivables',
      'payables',
      'salesByProduct',
      'salesByCustomer',
      'purchasesBySupplier',
      'purchasesByProduct',
      'expensesByCategory',
      'costCenterProfitAndLoss',
      'scenarioComparison',
      'interestCharges',
      'interestLedgerCalculations',
      'interestLedgerCharges',
      'journalLedger',
      'trialBalance',
      'profitAndLoss',
      'balanceSheet',
      'cashMovement',
      'accountLedger',
      'gstOutwardRegister',
      'gst3bOutwardSummary',
      'gstr3bWorkpapers',
      'gstr3bOfflineUtility',
      'gstr1Workpapers',
      'gstr1EcoOperator',
      'gstr1OfflineCsv',
      'gstReadiness',
      'gst2aReconciliation',
      'gst2bReconciliation',
      'tallyVoucherHistory',
      'importedHistory',
    };
    String selected = 'sales';
    String format = 'CSV';
    String selectedBusinessGstin = '';
    final businessRegistrations = gstRegistrationsForBusiness(
      data['business'] as Map,
    );
    var reportFrom = DateTime(DateTime.now().year, 1, 1);
    var reportThrough = DateTime.now();
    final path = TextEditingController();
    final utilityTemplatePath = TextEditingController();
    final request = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('Export data or report'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Exported files are not encrypted. Save them somewhere private.',
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selected,
                  decoration: const InputDecoration(
                    labelText: 'Records to export',
                  ),
                  items: options.entries
                      .map(
                        (e) => DropdownMenuItem(
                          value: e.value,
                          child: Text(e.key),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => refresh(() {
                    selected = v!;
                    if (selected == 'gstr3bOfflineUtility') {
                      final now = DateTime.now();
                      reportFrom = DateTime(now.year, now.month, 1);
                      reportThrough = now;
                    }
                  }),
                ),
                if (selected == 'gstr1Workpapers' ||
                    selected == 'gstr1EcoOperator' ||
                    selected == 'gstr3bWorkpapers' ||
                    selected == 'gstr3bOfflineUtility' ||
                    selected == 'gstr1OfflineCsv') ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: selectedBusinessGstin,
                    decoration: const InputDecoration(
                      labelText: 'Business GSTIN',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('All registrations'),
                      ),
                      ...businessRegistrations.map(
                        (registration) => DropdownMenuItem(
                          value: '${registration['gstin']}',
                          child: Text(
                            '${registration['name']} · ${registration['gstin']}',
                          ),
                        ),
                      ),
                    ],
                    onChanged: (value) =>
                        refresh(() => selectedBusinessGstin = value ?? ''),
                  ),
                ],
                if (selected == 'gstr3bOfflineUtility') ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final selectedFile = await openFile(
                        acceptedTypeGroups: const [
                          XTypeGroup(
                            label: 'GSTN GSTR-3B Offline Utility',
                            extensions: ['xlsm'],
                          ),
                        ],
                      );
                      if (selectedFile != null) {
                        refresh(
                          () => utilityTemplatePath.text = selectedFile.path,
                        );
                      }
                    },
                    icon: const Icon(Icons.folder_open_outlined),
                    label: Text(
                      utilityTemplatePath.text.isEmpty
                          ? 'Choose GSTN .xlsm utility'
                          : 'GSTN utility selected',
                    ),
                  ),
                  if (utilityTemplatePath.text.isNotEmpty)
                    Text(
                      utilityTemplatePath.text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: muted, fontSize: 12),
                    ),
                ],
                if (selected == 'trialBalance' ||
                    selected == 'accountingIntegrity' ||
                    selected == 'budgetVariance') ...[
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: ctx,
                        initialDate: reportThrough,
                        firstDate: DateTime(1900),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) {
                        refresh(() => reportThrough = picked);
                      }
                    },
                    child: Text(
                      'As of ${_date(reportThrough.toIso8601String())}',
                    ),
                  ),
                ] else if (dateFilteredKinds.contains(selected)) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: reportFrom,
                              firstDate: DateTime(1900),
                              lastDate: DateTime(2100),
                            );
                            if (picked != null) {
                              refresh(() => reportFrom = picked);
                            }
                          },
                          child: Text(
                            'From ${_date(reportFrom.toIso8601String())}',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: reportThrough,
                              firstDate: DateTime(1900),
                              lastDate: DateTime(2100),
                            );
                            if (picked != null) {
                              refresh(() => reportThrough = picked);
                            }
                          },
                          child: Text(
                            'Through ${_date(reportThrough.toIso8601String())}',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: path,
                  decoration: InputDecoration(
                    labelText: selected == 'gstr3bOfflineUtility'
                        ? 'Output workbook path'
                        : 'Destination path (extension added if needed)',
                    hintText: selected == 'gstr3bOfflineUtility'
                        ? r'E:\Exports\GSTR-3B-draft'
                        : r'E:\Exports\sales',
                  ),
                ),
                if (selected == 'gstr3bOfflineUtility')
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Choose one return month. The app creates a separate draft copy, clears template demo entries, and keeps the GSTN macros. Review all unsupported sections in Excel before using the utility.',
                    ),
                  ),
                if (selected == 'gstr1OfflineCsv')
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Choose an output folder. Matching section CSVs and a validation note will be created for import into the GSTN Returns Offline Tool. These are not portal upload JSON.',
                    ),
                  ),
                const SizedBox(height: 12),
                if (selected != 'gstr1OfflineCsv' &&
                    selected != 'gstr3bOfflineUtility')
                  DropdownButtonFormField<String>(
                    initialValue: format,
                    decoration: const InputDecoration(labelText: 'File format'),
                    items: const ['CSV', 'Excel (.xlsx)', 'PDF']
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(value),
                          ),
                        )
                        .toList(),
                    onChanged: (value) =>
                        refresh(() => format = value ?? 'CSV'),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed:
                  selected == 'gstr3bOfflineUtility' &&
                      utilityTemplatePath.text.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, {
                      'kind': selected,
                      'path': path.text.trim(),
                      'template': utilityTemplatePath.text.trim(),
                      'format': selected == 'gstr1OfflineCsv'
                          ? 'GSTN CSV'
                          : selected == 'gstr3bOfflineUtility'
                          ? 'GSTN XLSM'
                          : format,
                      'from': reportFrom.toIso8601String(),
                      'through': reportThrough.toIso8601String(),
                      'businessGstin': selectedBusinessGstin,
                    }),
              child: const Text('Export'),
            ),
          ],
        ),
      ),
    );
    if (request == null || request['path']!.isEmpty) return;
    final kind = request['kind']!;
    final outputFormat = request['format']!;
    final exportFrom = DateTime.tryParse(request['from'] ?? '');
    final exportThrough = DateTime.tryParse(request['through'] ?? '');
    if (dateFilteredKinds.contains(kind) &&
        exportFrom != null &&
        exportThrough != null &&
        exportFrom.isAfter(exportThrough)) {
      _notice('The start date must be on or before the end date.');
      return;
    }
    if (kind == 'gstr3bOfflineUtility') {
      await _exportGstr3bOfflineUtility(
        request['template'] ?? '',
        request['path']!,
        from: exportFrom,
        through: exportThrough,
        businessGstin: request['businessGstin'],
      );
      return;
    }
    if (kind == 'gstr1OfflineCsv') {
      await _exportGstr1OfflineCsv(
        request['path']!,
        from: exportFrom,
        through: exportThrough,
        businessGstin: request['businessGstin'],
      );
      return;
    }
    final rows = _exportRows(
      kind,
      from: exportFrom,
      through: exportThrough,
      businessGstin: request['businessGstin'],
    );
    final extension = switch (outputFormat) {
      'Excel (.xlsx)' => 'xlsx',
      'PDF' => 'pdf',
      _ => 'csv',
    };
    var destination = request['path']!;
    if (!destination.toLowerCase().endsWith('.$extension')) {
      destination = '$destination.$extension';
    }
    if (!await _allowPortableOutput(destination)) return;
    try {
      final bytes = switch (outputFormat) {
        'Excel (.xlsx)' => buildReportWorkbook(rows),
        'PDF' => await buildReportPdf(
          title: options.keys.firstWhere((name) => options[name] == kind),
          rows: rows,
        ),
        _ => Uint8List.fromList(
          utf8.encode(
            '\uFEFF${rows.map((row) => row.map(_csvCell).join(',')).join('\r\n')}',
          ),
        ),
      };
      final file = File(destination);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
      _notice('Exported ${rows.length - 1} rows to ${file.path}.');
    } catch (e) {
      _notice(
        'Could not create the $outputFormat export. Check the destination path. $e',
      );
    }
  }

  Future<void> _exportGstr3bOfflineUtility(
    String templatePath,
    String destination, {
    DateTime? from,
    DateTime? through,
    String? businessGstin,
  }) async {
    if (businessGstin == null || businessGstin.trim().isEmpty) {
      _notice(
        'Choose one business GSTIN. GST returns are prepared one registration at a time.',
      );
      return;
    }
    if (from == null ||
        through == null ||
        from.year != through.year ||
        from.month != through.month) {
      _notice('Choose a start and end date in the same calendar month.');
      return;
    }
    if (templatePath.trim().isEmpty || !await File(templatePath).exists()) {
      _notice('Choose an existing GSTN GSTR-3B .xlsm utility workbook.');
      return;
    }
    var outputPath = destination.trim();
    if (outputPath.isEmpty) {
      _notice('Enter a destination path for the prepared workbook.');
      return;
    }
    if (!outputPath.toLowerCase().endsWith('.xlsm')) {
      outputPath = '$outputPath.xlsm';
    }
    final sourceIdentity = File(templatePath).absolute.path
        .replaceAll('/', '\\')
        .toLowerCase();
    final outputIdentity = File(outputPath).absolute.path
        .replaceAll('/', '\\')
        .toLowerCase();
    if (sourceIdentity == outputIdentity) {
      _notice(
        'Choose a different output path. The original GSTN utility is kept unchanged.',
      );
      return;
    }
    if (!await _allowPortableOutput(outputPath)) return;
    try {
      final prepared = prepareGstr3bOfflineUtility(
        templateBytes: await File(templatePath).readAsBytes(),
        data: data,
        businessGstin: businessGstin,
        period: from,
      );
      final outputFile = File(outputPath);
      await outputFile.parent.create(recursive: true);
      await outputFile.writeAsBytes(prepared.bytes, flush: true);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('GSTR-3B draft workbook prepared'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Prepared ${prepared.populatedCellCount} input fields in a copy of the GSTN utility. The original workbook and its macros were preserved. Open the copy in Excel, review every section, then use the GSTN utility to validate and generate its JSON. This does not file the return.',
                  ),
                  const SizedBox(height: 12),
                  for (final note in prepared.reviewNotes)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('•  '),
                          Expanded(child: Text(note)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } catch (error) {
      _notice(
        'The GSTN workbook was not created. Check the selected template and destination. $error',
      );
    }
  }

  Future<void> _exportGstr1OfflineCsv(
    String destination, {
    DateTime? from,
    DateTime? through,
    String? businessGstin,
  }) async {
    if (businessGstin == null || businessGstin.trim().isEmpty) {
      _notice(
        'Choose one business GSTIN. GSTN returns are prepared one registration at a time.',
      );
      return;
    }
    if (!await _allowPortableOutput(destination, isDirectory: true)) return;
    try {
      final rows = buildGstr1WorkpaperReport(
        data,
        from: from,
        through: through,
        businessGstin: businessGstin,
      );
      final table15ReviewWorkpaper = buildEcommerceOperatorSupplyWorkpaper(
        (data['ecommerceOperatorSupplies'] as List? ?? const [])
            .whereType<Map>()
            .toList(),
        from: from,
        through: through,
        businessGstin: businessGstin,
      );
      final periods = <String>{
        ...rows.skip(1).map((row) => row[1]).where((p) => p.isNotEmpty).toSet(),
        ...table15ReviewWorkpaper
            .skip(1)
            .map((row) {
              final parts = row[1].split('-');
              if (parts.length != 3) return '';
              final day = int.tryParse(parts[0]);
              final month = int.tryParse(parts[1]);
              final year = int.tryParse(parts[2]);
              if (day == null || month == null || year == null) return '';
              return '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';
            })
            .where((period) => period.isNotEmpty),
      };
      if (periods.isEmpty) {
        _notice(
          'No GSTR-1 rows were found for this registration and date range.',
        );
        return;
      }
      if (periods.length > 1) {
        _notice(
          'Export one calendar month at a time. GSTN document summaries are reported per return period.',
        );
        return;
      }
      final sales = (data['sales'] as List? ?? const []).whereType<Map>();
      final contacts = (data['contacts'] as List? ?? const []).whereType<Map>();
      final invoices = {for (final sale in sales) '${sale['id']}': sale};
      final contactById = {
        for (final contact in contacts) '${contact['id']}': contact,
      };
      final creditTypes = <String, String>{};
      for (final note
          in (data['returns'] as List? ?? const []).whereType<Map>()) {
        if (note['kind'] != 'sale') continue;
        final invoice = invoices['${note['originalId']}'];
        if (invoice == null) continue;
        final contact = contactById['${invoice['contactId']}'];
        final business = data['business'] as Map? ?? const {};
        final issuerGstin =
            '${invoice['businessGstin'] ?? business['gstin'] ?? ''}'.trim();
        final receiverGstin = '${contact?['gstin'] ?? ''}'.trim();
        final issuerState = issuerGstin.length >= 2
            ? issuerGstin.substring(0, 2)
            : '${invoice['businessGstState'] ?? business['gstState'] ?? ''}'
                  .trim();
        final receiverState = receiverGstin.length >= 2
            ? receiverGstin.substring(0, 2)
            : '${contact?['gstState'] ?? ''}'.trim();
        final invoiceDate = DateTime.tryParse('${invoice['date'] ?? ''}');
        final threshold =
            invoiceDate != null && invoiceDate.isBefore(DateTime(2024, 8))
            ? 250000.0
            : 100000.0;
        creditTypes['${note['number']}'] =
            issuerState.isNotEmpty &&
                receiverState.isNotEmpty &&
                issuerState != receiverState &&
                _number(invoice['amount']) > threshold
            ? 'B2CL'
            : 'B2CS';
      }
      final result = buildGstr1OfflineCsvExport(
        rows,
        unregisteredCreditNoteTypes: creditTypes,
        table15ReviewWorkpaper: table15ReviewWorkpaper,
      );
      if (result.files.isEmpty) {
        _notice('No supported GSTR-1 section rows were found for this range.');
        return;
      }
      final period = periods.single;
      final runFolder =
          'GSTR1_${period}_${businessGstin.trim()}_${DateTime.now().microsecondsSinceEpoch}';
      final directory = Directory(
        '${Directory(destination).path}${Platform.pathSeparator}$runFolder',
      );
      await directory.create(recursive: true);
      for (final entry in result.files.entries) {
        await File('${directory.path}${Platform.pathSeparator}${entry.key}')
            .writeAsString(encodeGstr1Csv(entry.value), flush: true);
      }
      final note = <String>[
        'Aangan GSTR-1 section CSV export',
        'Prepared for import into the GSTN Returns Offline Tool. This is not GSTN JSON and is not a filed or filing-ready return.',
        'Review all rows, reconcile them with source invoices and the GST Portal, then validate in the current GSTN Returns Offline Tool.',
        'The exporter checks HSN/SAC syntax and 4/6/8-digit length. Confirm each code exists in the GSTN HSN master and use the minimum digit length applicable to your turnover.',
        'Reverse charge defaults to N; invoice type defaults to Regular B2B; the standard invoice rows leave e-commerce GSTIN and applicable-rate fields blank. Table 14 operator details, when recorded, are included separately in eco.csv.',
        'eco.csv, at.csv, atadj.csv, and table15-review.csv are Aangan review summaries, not verified GSTN templates. Check them against source records and the current GSTN tool. Amendments and actual filing remain unsupported.',
        'The document summary counts saved invoices and credit notes. Aangan has no canceled-document records, so the exported cancelled count is zero.',
        if (result.issues.isNotEmpty) ...[
          '',
          'Validation issues requiring review:',
          ...result.issues.map((issue) => '- $issue'),
        ],
      ].join('\r\n');
      await File(
        '${directory.path}${Platform.pathSeparator}README-validation.txt',
      ).writeAsString(note, flush: true);
      _notice(
        'Exported ${result.files.length} GSTN section CSVs to ${directory.path}; review README-validation.txt before importing.',
      );
    } catch (error) {
      _notice(
        'Could not export GSTR-1 section CSVs. Check the destination folder. $error',
      );
    }
  }

  List<List<String>> _exportRows(
    String kind, {
    DateTime? from,
    DateTime? through,
    String? businessGstin,
  }) {
    if (kind == 'interestCalculations') {
      final rows = interestCalculationRows(
        data,
        asOf: through ?? DateTime.now(),
      );
      return [
        [
          'Contact',
          'Type',
          'Invoice',
          'Invoice date',
          'Due date',
          'Open principal',
          'Annual rate (%)',
          'Days',
          'History detail',
          'Annual rate periods',
          'Interest accrued',
          'Previously charged',
          'Unposted interest',
        ],
        for (final row in rows)
          [
            '${row['contact']}',
            '${row['contactType']}',
            '${row['number']}',
            '${row['invoiceDate'] ?? ''}',
            '${row['dueDate'] ?? ''}',
            '${row['principal']}',
            '${row['annualRate']}',
            '${row['days']}',
            row['historyComplete'] == true
                ? 'Dated payments and returns'
                : 'Missing event detail; invoice-date fallback',
            (row['ratePeriods'] as List? ?? const [])
                .whereType<Map>()
                .map((period) => '${period['from']}: ${period['annualRate']}%')
                .join('; '),
            '${row['interest']}',
            '${row['previouslyCharged']}',
            '${row['unpostedInterest']}',
          ],
      ];
    }
    if (kind == 'ledgerInterestCalculations') {
      final rows = ledgerInterestRows(data, asOf: through ?? DateTime.now());
      return [
        [
          'Ledger',
          'Balance basis',
          'Balance',
          'Annual rate (%)',
          'Day-count basis',
          'Days',
          'History detail',
          'Interest accrued',
          'Unposted interest',
        ],
        for (final row in rows)
          [
            '${row['account']}',
            '${row['balanceType']}',
            '${row['balance']}',
            '${row['annualRate']}',
            '${row['dayBasis']}',
            '${row['days']}',
            row['historyComplete'] == true
                ? 'Dated journal history'
                : 'Imported journal detail excluded',
            '${row['interest']}',
            '${row['unpostedInterest']}',
          ],
      ];
    }
    if (kind == 'gstOutwardRegister') {
      return buildGstOutwardRegister(data, from: from, through: through);
    }
    if (kind == 'gst3bOutwardSummary') {
      return buildGstr3bOutwardSummary(data, from: from, through: through);
    }
    if (kind == 'gstr1Workpapers') {
      return buildGstr1WorkpaperReport(
        data,
        from: from,
        through: through,
        businessGstin: businessGstin,
      );
    }
    if (kind == 'gstr1EcoOperator') {
      return buildEcommerceOperatorSupplyWorkpaper(
        (data['ecommerceOperatorSupplies'] as List? ?? const [])
            .whereType<Map>()
            .toList(),
        from: from,
        through: through,
        businessGstin: businessGstin,
      );
    }
    if (kind == 'gstr3bWorkpapers') {
      return buildGstr3bWorkpaperReport(
        data,
        from: from,
        through: through,
        businessGstin: businessGstin,
      );
    }
    if (kind == 'gstReadiness') {
      return buildGstFilingReadinessReport(data, from: from, through: through);
    }
    if (kind == 'gst2bReconciliation') {
      return buildGstr2bReconciliationReport(
        data,
        from: from,
        through: through,
      );
    }
    if (kind == 'tallyVoucherHistory') {
      return buildTallyVoucherHistoryExportRowsForWorkspace(
        data,
        from: from,
        through: through,
      );
    }
    if (kind == 'tallyImportControls') {
      return buildTallyVoucherImportControlExportRows(
        (data['tallyVoucherImportBatches'] as List? ?? const [])
            .whereType<Map>()
            .toList(),
      );
    }
    if (kind == 'importedHistory') {
      final importedRecords = <Map>[];
      final identities = <String>{};
      for (final key in const [
        'sales',
        'purchases',
        'payments',
        'journals',
        'legacyVoucherHistory',
      ]) {
        for (final record
            in (data[key] as List? ?? const []).whereType<Map>()) {
          if (record['legacyImported'] != true ||
              !_withinReportRange(record['date'], from, through)) {
            continue;
          }
          final number =
              '${record['sourceVoucherNumber'] ?? record['number'] ?? ''}';
          final recordDate = '${record['date'] ?? ''}'.split('T').first;
          final identity =
              '${record['legacySource'] ?? ''}|${record['sourceVoucherType'] ?? record['historyKind'] ?? ''}|${number.toLowerCase()}|$recordDate';
          if (number.isNotEmpty && !identities.add(identity)) continue;
          importedRecords.add({
            'recordType': key,
            ...Map<String, dynamic>.from(record),
          });
        }
      }
      importedRecords.sort(
        (a, b) => '${b['date'] ?? ''}'.compareTo('${a['date'] ?? ''}'),
      );
      return [
        [
          'Record type',
          'Source',
          'Voucher type',
          'Document number',
          'Date',
          'Contact',
          'Amount',
          'Historical paid amount',
          'Narration',
          'Details (JSON)',
        ],
        for (final record in importedRecords)
          [
            '${record['recordType']}',
            '${record['legacySource'] ?? ''}',
            '${record['sourceVoucherType'] ?? record['historyKind'] ?? ''}',
            '${record['sourceVoucherNumber'] ?? record['number'] ?? ''}',
            '${record['date'] ?? ''}',
            '${record['contact'] ?? ''}',
            '${record['amount'] ?? ''}',
            '${record['sourcePaid'] ?? ''}',
            '${record['note'] ?? record['narration'] ?? ''}',
            jsonEncode(
              record['items'] ??
                  record['entries'] ??
                  record['ledgerEntries'] ??
                  const [],
            ),
          ],
      ];
    }
    if (kind == 'gst2aReconciliation') {
      return buildGstrPurchaseReconciliationReport(
        data,
        statementType: 'GSTR-2A',
        from: from,
        through: through,
      );
    }
    if (kind == 'journalLedger') {
      final journals = (data['journals'] as List? ?? const [])
          .cast<Map>()
          .where(
            (journal) => _withinReportRange(journal['date'], from, through),
          );
      return [
        ['Date', 'Reference', 'User', 'Account', 'Debit', 'Credit'],
        for (final journal in journals)
          for (final entry
              in (journal['entries'] as List? ?? const []).cast<Map>())
            [
              '${journal['date'] ?? ''}',
              '${journal['reference'] ?? ''}',
              '${journal['user'] ?? ''}',
              '${entry['account'] ?? ''}',
              '${_number(entry['debit'])}',
              '${_number(entry['credit'])}',
            ],
      ];
    }
    if (kind == 'trialBalance') {
      final report = trialBalanceReport(data, through: through);
      return [
        ['Account', 'Type', 'Debit balance', 'Credit balance'],
        for (final account in report['accounts'] as List<Map<String, dynamic>>)
          [
            account['account'],
            account['type'],
            '${account['debitBalance']}',
            '${account['creditBalance']}',
          ],
        ['TOTAL', '', '${report['debitTotal']}', '${report['creditTotal']}'],
        if ((report['difference'] as double).abs() > 0.009)
          [
            'OUT OF BALANCE',
            '',
            '${((report['difference'] as double).clamp(0, double.infinity))}',
            '${((-((report['difference'] as double))).clamp(0, double.infinity))}',
          ],
        if ((report['warnings'] as List).isNotEmpty) ...[
          <String>[],
          ['Warning', 'Reference', 'Issue', 'Difference'],
          for (final warning
              in report['warnings'] as List<Map<String, dynamic>>)
            [
              '${warning['date']}',
              '${warning['reference']}',
              '${warning['reason']}',
              warning['difference'] is num &&
                      (warning['difference'] as num).isFinite
                  ? '${warning['difference']}'
                  : '—',
            ],
        ],
      ];
    }
    if (kind == 'accountingIntegrity') {
      final report = accountingIntegrityReport(data, through: through);
      final trial = report['trialBalance'] as Map;
      final balance = report['balanceSheet'] as Map;
      final postings = report['transactionPostingChecks'] as Map;
      final warnings = (report['warnings'] as List).whereType<Map>();
      return [
        ['Check', 'Status', 'Difference / details'],
        [
          'Trial balance',
          _number(trial['difference']).abs() <= 0.009 ? 'Balanced' : 'Review',
          '${trial['difference']}',
        ],
        [
          'Balance sheet',
          _number(balance['difference']).abs() <= 0.009 ? 'Balanced' : 'Review',
          '${balance['difference']}',
        ],
        [
          'Transaction journals checked',
          'Informational',
          '${postings['checked']}',
        ],
        [
          'Payments needing journal review',
          _number(postings['unverifiedPayments']) == 0 ? 'Clear' : 'Review',
          '${postings['unverifiedPayments']}',
        ],
        [
          'Inventory costs needing review',
          _number(postings['unverifiedInventoryCosts']) == 0
              ? 'Clear'
              : 'Review',
          '${postings['unverifiedInventoryCosts']}',
        ],
        [
          'Historical journals excluded',
          'Informational',
          '${report['historicalJournalsExcluded']}',
        ],
        <String>[],
        ['Date', 'Reference', 'Issue', 'Difference'],
        for (final warning in warnings)
          [
            '${warning['date'] ?? ''}',
            '${warning['reference'] ?? ''}',
            '${warning['reason'] ?? ''}',
            warning['difference'] is num &&
                    (warning['difference'] as num).isFinite
                ? '${warning['difference']}'
                : '',
          ],
      ];
    }
    if (kind == 'costCenterProfitAndLoss') {
      final report = costCenterProfitAndLoss(
        data,
        from: from ?? DateTime(1900),
        through: through ?? DateTime.now(),
      );
      return [
        ['Category', 'Cost centre', 'Income', 'Expenses', 'Net profit'],
        for (final row in report)
          [
            '${row['category']}',
            '${row['center']}',
            '${row['income']}',
            '${row['expenses']}',
            '${row['netProfit']}',
          ],
      ];
    }
    if (kind == 'budgetVariance') {
      final report = budgetVarianceReport(
        data,
        asOf: through ?? DateTime.now(),
      );
      return [
        [
          'Budget',
          'Account',
          'Account type',
          'Cost centre',
          'Period start',
          'Period end',
          'Budget',
          'Plan to date',
          'Actual to date',
          'Remaining for period',
          'Favourable variance',
          'Status',
        ],
        for (final row in report)
          [
            '${row['name']}',
            '${row['account']}',
            '${row['accountType']}',
            '${row['costCenter']}',
            '${row['periodStart']}',
            '${row['periodEnd']}',
            '${row['budget']}',
            '${row['plannedToDate']}',
            '${row['actualToDate']}',
            '${row['remainingForPeriod']}',
            '${row['favorableVariance']}',
            '${row['status']}',
          ],
      ];
    }
    if (kind == 'scenarioComparison') {
      final fromDate = from ?? DateTime(1900);
      final throughDate = through ?? DateTime.now();
      final scenarios = (data['scenarios'] as List? ?? const [])
          .whereType<Map>()
          .where((scenario) => scenario['active'] != false);
      const labels = {
        'income': 'Income',
        'expenses': 'Expenses',
        'netProfit': 'Net profit',
        'assets': 'Assets',
        'liabilities': 'Liabilities',
        'equity': 'Equity',
        'netCashMovement': 'Net cash movement',
        'closingCashAndBank': 'Closing cash and bank',
        'receivables': 'Receivables',
        'payables': 'Payables',
        'inventoryValue': 'Inventory value',
      };
      const keys = [
        'income',
        'expenses',
        'netProfit',
        'assets',
        'liabilities',
        'equity',
        'netCashMovement',
        'closingCashAndBank',
        'receivables',
        'payables',
        'inventoryValue',
      ];
      final rows = <List<String>>[];
      for (final scenario in scenarios) {
        final report = scenarioFinancialComparison(
          data,
          '${scenario['id']}',
          from: fromDate,
          through: throughDate,
        );
        for (final key in keys) {
          rows.add([
            '${scenario['name']}',
            labels[key] ?? '${key[0].toUpperCase()}${key.substring(1)}',
            '${(report['actual'] as Map)[key]}',
            '${(report['projected'] as Map)[key]}',
            '${(report['variance'] as Map)[key]}',
            '${report['from']}',
            '${report['through']}',
          ]);
        }
      }
      return [
        [
          'Scenario',
          'Value',
          'Actual',
          'Projected',
          'Variance',
          'From',
          'Through',
        ],
        ...rows,
      ];
    }
    if (kind == 'scenarios') {
      return [
        ['Name', 'Include actuals', 'Included voucher types', 'Status'],
        for (final scenario
            in (data['scenarios'] as List? ?? const []).whereType<Map>())
          [
            '${scenario['name'] ?? ''}',
            scenario['includeActuals'] == false ? 'No' : 'Yes',
            (scenario['includedVoucherTypes'] as List? ?? const []).join(', '),
            scenario['active'] == false ? 'Inactive' : 'Active',
          ],
      ];
    }
    if (kind == 'scenarioVouchers') {
      final scenarios = {
        for (final scenario
            in (data['scenarios'] as List? ?? const []).whereType<Map>())
          '${scenario['id']}': scenario,
      };
      return [
        [
          'Scenario',
          'Type',
          'Reference',
          'Date',
          'Applicable through',
          'User',
          'Entries',
          'Status',
        ],
        for (final voucher
            in (data['scenarioVouchers'] as List? ?? const [])
                .whereType<Map>()
                .where(
                  (voucher) =>
                      _withinReportRange(voucher['date'], from, through),
                ))
          [
            '${scenarios['${voucher['scenarioId']}']?['name'] ?? ''}',
            '${voucher['voucherType'] ?? ''}',
            '${voucher['reference'] ?? ''}',
            '${voucher['date'] ?? ''}',
            '${voucher['applicableUntil'] ?? ''}',
            '${voucher['user'] ?? ''}',
            jsonEncode(voucher['entries'] ?? const []),
            voucher['active'] == false ? 'Inactive' : 'Active',
          ],
      ];
    }
    if (kind == 'budgets') {
      final chart = chartOfAccounts(data);
      final centres = {
        for (final centre
            in (data['costCenters'] as List? ?? const []).whereType<Map>())
          '${centre['id']}': centre,
      };
      return [
        [
          'Name',
          'Account',
          'Account type',
          'Cost centre',
          'Period start',
          'Period end',
          'Amount',
          'Status',
        ],
        for (final budget
            in (data['budgets'] as List? ?? const []).whereType<Map>())
          [
            '${budget['name'] ?? ''}',
            '${budget['account'] ?? ''}',
            '${budget['accountType'] ?? chart['${budget['account'] ?? ''}'] ?? ''}',
            centres['${budget['costCenterId'] ?? ''}']?['name']?.toString() ??
                'All centres',
            '${budget['periodStart'] ?? ''}',
            '${budget['periodEnd'] ?? ''}',
            '${budget['amount'] ?? ''}',
            budget['active'] == false ? 'Inactive' : 'Active',
          ],
      ];
    }
    if (kind == 'profitAndLoss' ||
        kind == 'balanceSheet' ||
        kind == 'cashMovement' ||
        kind == 'accountLedger') {
      final fromDate = from ?? DateTime(1900);
      final throughDate = through ?? DateTime.now();
      if (kind == 'profitAndLoss') {
        final report = profitAndLoss(
          data,
          from: fromDate,
          through: throughDate,
        );
        final income = report['income'] as Map<String, double>;
        final expenses = report['expenses'] as Map<String, double>;
        return [
          ['Statement', 'Account', 'Amount'],
          ...income.entries.map((e) => ['Income', e.key, '${e.value}']),
          ['Income', 'Total income', '${report['totalIncome']}'],
          ...expenses.entries.map((e) => ['Expense', e.key, '${e.value}']),
          ['Expense', 'Total expenses', '${report['totalExpenses']}'],
          ['Profit and loss', 'Net profit', '${report['netProfit']}'],
        ];
      }
      if (kind == 'balanceSheet') {
        final report = balanceSheet(data, asOf: throughDate);
        final assets = report['assets'] as Map<String, double>;
        final liabilities = report['liabilities'] as Map<String, double>;
        final equity = report['equity'] as Map<String, double>;
        return [
          ['Section', 'Account', 'Amount'],
          ...assets.entries.map((e) => ['Assets', e.key, '${e.value}']),
          ['Assets', 'Total assets', '${report['totalAssets']}'],
          ...liabilities.entries.map(
            (e) => ['Liabilities', e.key, '${e.value}'],
          ),
          ['Liabilities', 'Total liabilities', '${report['totalLiabilities']}'],
          ...equity.entries.map((e) => ['Equity', e.key, '${e.value}']),
          [
            'Balance sheet',
            'Liabilities and equity',
            '${report['liabilitiesAndEquity']}',
          ],
          ['Balance sheet', 'Unbalanced difference', '${report['difference']}'],
        ];
      }
      if (kind == 'cashMovement') {
        final report = cashMovement(data, from: fromDate, through: throughDate);
        return [
          ['Measure', 'Amount'],
          ['Opening cash and bank', '${report['openingCashAndBank']}'],
          ['Cash and bank inflows', '${report['inflows']}'],
          ['Cash and bank outflows', '${report['outflows']}'],
          ['Net movement', '${report['netMovement']}'],
          ['Closing cash and bank', '${report['closingCashAndBank']}'],
        ];
      }
      final accounts = chartOfAccounts(data).keys.toList()..sort();
      return [
        ['Account', 'Date', 'Reference', 'Debit', 'Credit'],
        for (final name in accounts)
          for (final entry
              in (accountLedger(
                        data,
                        account: name,
                        from: fromDate,
                        through: throughDate,
                      )['entries']
                      as List)
                  .cast<Map>())
            [
              name,
              '${entry['date']}',
              '${entry['reference']}',
              '${entry['debit']}',
              '${entry['credit']}',
            ],
      ];
    }
    if (kind == 'receivables' || kind == 'payables') {
      final key = kind == 'receivables' ? 'sales' : 'purchases';
      final records =
          (data[key] as List)
              .cast<Map>()
              .where((invoice) => invoice['legacyImported'] != true)
              .where(
                (invoice) => _withinReportRange(invoice['date'], from, through),
              )
              .map((invoice) {
                final amount = baseInvoiceOutstanding(invoice);
                final due = DateTime.tryParse(
                  '${invoice['dueDate'] ?? invoice['date']}',
                );
                return {
                  'contact': invoice['contact'],
                  'number': invoice['number'],
                  'date': invoice['date'],
                  'dueDate': invoice['dueDate'] ?? invoice['date'],
                  'daysLate': due != null && due.isBefore(DateTime.now())
                      ? DateTime.now().difference(due).inDays
                      : 0,
                  'open': amount,
                  'status': invoice['status'],
                };
              })
              .where((invoice) => _number(invoice['open']) > 0)
              .toList()
            ..sort(
              (a, b) =>
                  _number(b['daysLate']).compareTo(_number(a['daysLate'])),
            );
      return [
        [
          'Contact',
          'Invoice',
          'Invoice date',
          'Due date',
          'Days overdue',
          'Open balance',
          'Status',
        ],
        for (final invoice in records)
          [
            '${invoice['contact']}',
            '${invoice['number']}',
            '${invoice['date']}',
            '${invoice['dueDate']}',
            '${invoice['daysLate']}',
            '${invoice['open']}',
            '${invoice['status']}',
          ],
      ];
    }
    if (kind == 'inventoryReport') {
      return [
        [
          'Name',
          'SKU',
          'Category',
          'Quantity',
          'Unit',
          'Purchase price per unit',
          'Average cost per unit',
          'Stock value at average cost',
          'Minimum',
          'Low stock',
        ],
        for (final p in (data['products'] as List).cast<Map>())
          [
            '${p['name']}',
            '${p['sku']}',
            '${p['category']}',
            '${p['stock']}',
            '${p['unit']}',
            '${p['cost']}',
            '${p['averageCost'] ?? p['cost']}',
            _money(
              _number(p['stock']) * _number(p['averageCost'] ?? p['cost']),
            ),
            '${p['minimum']}',
            _number(p['stock']) <= _number(p['minimum']) ? 'Yes' : 'No',
          ],
      ];
    }
    if (kind == 'slowMovingProducts') {
      final lastSaleByProduct = <String, DateTime>{};
      for (final sale in (data['sales'] as List).cast<Map>()) {
        if (sale['legacyImported'] == true || sale['isReturn'] == true) {
          continue;
        }
        final date = DateTime.tryParse('${sale['date']}');
        if (date == null) continue;
        final lines = (sale['items'] as List?)?.cast<Map>() ?? [sale];
        for (final line in lines) {
          final id = '${line['productId'] ?? sale['productId'] ?? ''}';
          if (id.isEmpty) continue;
          final previous = lastSaleByProduct[id];
          if (previous == null || date.isAfter(previous)) {
            lastSaleByProduct[id] = date;
          }
        }
      }
      final cutoff = DateTime.now().subtract(const Duration(days: 60));
      final products = (data['products'] as List).cast<Map>().where((product) {
        final lastSale = lastSaleByProduct['${product['id']}'];
        return lastSale == null || lastSale.isBefore(cutoff);
      }).toList()..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
      return [
        [
          'Product',
          'SKU',
          'Current stock',
          'Stock value at average cost',
          'Last sale',
          'Days since sale',
        ],
        for (final product in products)
          [
            '${product['name']}',
            '${product['sku']}',
            '${product['stock']}',
            _money(
              _number(product['stock']) *
                  _number(product['averageCost'] ?? product['cost']),
            ),
            (lastSaleByProduct['${product['id']}']
                    ?.toIso8601String()
                    .split('T')
                    .first ??
                'No sales recorded'),
            lastSaleByProduct['${product['id']}'] == null
                ? '—'
                : '${DateTime.now().difference(lastSaleByProduct['${product['id']}']!).inDays}',
          ],
      ];
    }
    if (kind == 'businessSnapshot') {
      final insights = businessInsights(data);
      final sales = (data['sales'] as List)
          .where((sale) => sale['legacyImported'] != true)
          .fold<double>(
            0,
            (sum, sale) =>
                sum + _number(sale['amount']) - _number(sale['returnedAmount']),
          );
      final purchases = (data['purchases'] as List)
          .where((record) => record['legacyImported'] != true)
          .fold<double>(
            0,
            (sum, record) =>
                sum +
                _number(record['amount']) -
                _number(record['returnedAmount']),
          );
      final contacts = data['contacts'] as List;
      final receivables = customerReceivables(contacts);
      final customerAdvanceTotal = customerAdvances(contacts);
      final payables = supplierPayables(contacts);
      final supplierAdvanceTotal = supplierAdvances(contacts);
      return [
        ['Metric', 'Value'],
        ['Sales net of returns', '$sales'],
        ['Purchases net of returns', '$purchases'],
        ['Receivables', '$receivables'],
        ['Customer advances', '$customerAdvanceTotal'],
        ['Payables', '$payables'],
        ['Supplier advances', '$supplierAdvanceTotal'],
        [
          'Expenses',
          '${(data['expenses'] as List).fold<double>(0, (sum, e) => sum + _number(e['amount']))}',
        ],
        ['Cash movement estimate', '${insights['cashNet']}'],
        [
          'Month-over-month sales change %',
          '${insights['monthChangePercent'] ?? ''}',
        ],
        [
          'Estimated gross margin change points',
          '${insights['marginChangePoints'] ?? ''}',
        ],
      ];
    }
    if (kind == 'salesByProduct' ||
        kind == 'purchasesByProduct' ||
        kind == 'salesByCustomer' ||
        kind == 'purchasesBySupplier') {
      final salesMode = kind == 'salesByProduct' || kind == 'salesByCustomer';
      final productMode =
          kind == 'salesByProduct' || kind == 'purchasesByProduct';
      final key = salesMode ? 'sales' : 'purchases';
      final groups = <String, Map<String, dynamic>>{};
      for (final record in (data[key] as List).cast<Map>().where(
        (record) =>
            record['legacyImported'] != true &&
            _withinReportRange(record['date'], from, through),
      )) {
        final lines = (record['items'] as List?)?.cast<Map>() ?? [record];
        for (final item in lines) {
          final name = productMode
              ? '${item['product'] ?? record['product']}'
              : '${record['contact']}';
          final group = groups.putIfAbsent(
            name,
            () => {'quantity': 0.0, 'amount': 0.0, 'documents': <String>{}},
          );
          group['quantity'] =
              _number(group['quantity']) +
              _number(item['quantity'] ?? record['quantity']);
          group['amount'] =
              _number(group['amount']) +
              _number(item['amount'] ?? record['amount']);
          (group['documents'] as Set<String>).add('${record['number']}');
        }
      }
      if (salesMode) {
        for (final returned in (data['returns'] as List).cast<Map>().where(
          (r) =>
              r['kind'] == 'sale' &&
              r['legacyImported'] != true &&
              _withinReportRange(r['date'], from, through),
        )) {
          for (final item in (returned['items'] as List).cast<Map>()) {
            final name = kind == 'salesByProduct'
                ? '${item['product']}'
                : '${returned['contact']}';
            final group = groups.putIfAbsent(
              name,
              () => {'quantity': 0.0, 'amount': 0.0, 'documents': <String>{}},
            );
            group['quantity'] =
                _number(group['quantity']) - _number(item['quantity']);
            group['amount'] =
                _number(group['amount']) - _number(item['amount']);
          }
        }
      } else {
        for (final returned in (data['returns'] as List).cast<Map>().where(
          (r) =>
              r['kind'] == 'purchase' &&
              r['legacyImported'] != true &&
              _withinReportRange(r['date'], from, through),
        )) {
          for (final item in (returned['items'] as List).cast<Map>()) {
            final name = productMode
                ? '${item['product']}'
                : '${returned['contact']}';
            final group = groups.putIfAbsent(
              name,
              () => {'quantity': 0.0, 'amount': 0.0, 'documents': <String>{}},
            );
            group['quantity'] =
                _number(group['quantity']) - _number(item['quantity']);
            group['amount'] =
                _number(group['amount']) - _number(item['amount']);
          }
        }
      }
      final rows = groups.entries.toList()
        ..sort(
          (a, b) =>
              _number(b.value['amount']).compareTo(_number(a.value['amount'])),
        );
      return [
        [
          productMode
              ? 'Product'
              : salesMode
              ? 'Customer'
              : 'Supplier',
          'Quantity',
          'Net amount',
          'Documents',
        ],
        for (final entry in rows)
          [
            entry.key,
            '${entry.value['quantity']}',
            '${entry.value['amount']}',
            '${(entry.value['documents'] as Set).length}',
          ],
      ];
    }
    if (kind == 'expensesByCategory') {
      final groups = <String, double>{};
      for (final expense in (data['expenses'] as List).cast<Map>().where(
        (expense) => _withinReportRange(expense['date'], from, through),
      )) {
        final category = '${expense['category']}';
        groups[category] = (groups[category] ?? 0) + _number(expense['amount']);
      }
      return [
        ['Category', 'Total amount'],
        for (final entry in groups.entries) [entry.key, '${entry.value}'],
      ];
    }
    if (kind == 'products') {
      return [
        [
          'Name',
          'SKU',
          'Category',
          'Unit',
          'Purchase price',
          'Average cost',
          'Price',
          'Tax',
          'GST treatment',
          'Stock',
          'Minimum',
          'Supplier lead time days',
        ],
        for (final p in (data['products'] as List))
          [
            '${p['name']}',
            '${p['sku']}',
            '${p['category']}',
            '${p['unit']}',
            '${p['cost']}',
            '${p['averageCost'] ?? p['cost']}',
            '${p['price']}',
            '${p['tax']}',
            gstTreatment(p),
            '${p['stock']}',
            '${p['minimum']}',
            '${p['supplierLeadTimeDays'] ?? 14}',
          ],
      ];
    }
    if (kind == 'customers' || kind == 'suppliers') {
      final type = kind == 'customers' ? 'Customer' : 'Supplier';
      return [
        ['Type', 'Name', 'Phone', 'Address', 'GSTIN', 'Balance'],
        for (final c in (data['contacts'] as List).where(
          (c) => c['type'] == type,
        ))
          [
            type,
            '${c['name']}',
            '${c['phone']}',
            '${c['address']}',
            '${c['gstin']}',
            '${c['balance']}',
          ],
      ];
    }
    if (kind == 'bankStatementRows') {
      return [
        [
          'Date',
          'Description',
          'Reference',
          'Amount',
          'Balance',
          'Status',
          'Matched journal',
          'Source statement',
        ],
        for (final row
            in (data['bankStatementRows'] as List? ?? const [])
                .whereType<Map>()
                .where((row) => _withinReportRange(row['date'], from, through)))
          [
            '${row['date']}',
            '${row['description']}',
            '${row['reference']}',
            '${row['amount']}',
            '${row['balance'] ?? ''}',
            '${row['status']}',
            '${row['matchedReference'] ?? ''}',
            '${row['sourceName'] ?? ''}',
          ],
      ];
    }
    if (kind == 'sales' || kind == 'purchases') {
      final records = data[kind] as List;
      return [
        [
          'Number',
          'Date',
          'Contact',
          'Product',
          'Quantity',
          'Unit',
          'Unit price',
          'Discount',
          'GST rate',
          'GST treatment',
          'Tax',
          'Amount',
          'Paid',
          'Payment mode',
          'Due date',
          'Status',
          'Record source',
          'Source voucher',
          'Currency',
          'Exchange rate to base',
          'Foreign unit price',
          'Foreign discount',
          'Foreign tax',
          'Foreign line amount',
          'Foreign invoice paid',
        ],
        for (final r in records.where(
          (record) => _withinReportRange(record['date'], from, through),
        ))
          for (final line in ((r['items'] as List?)?.cast<Map>() ?? [r]))
            [
              '${r['number']}',
              '${r['date']}',
              '${r['contact']}',
              '${line['product'] ?? r['product']}',
              '${line['quantity'] ?? r['quantity']}',
              '${line['unit'] ?? ''}',
              '${line['unitPrice'] ?? r['unitPrice']}',
              '${line['discount'] ?? r['discount'] ?? 0}',
              '${line['taxRate'] ?? r['taxRate']}',
              gstTreatment(line),
              '${line['tax'] ?? r['tax']}',
              '${line['amount'] ?? r['amount']}',
              '${r['legacyImported'] == true ? (r['sourcePaid'] ?? '') : r['paid']}',
              '${r['paymentMode']}',
              '${r['dueDate']}',
              '${r['status']}',
              (r['legacyImported'] == true
                  ? '${r['legacySource'] ?? 'Imported history'}'
                  : 'Aangan'),
              '${r['sourceVoucherType'] ?? ''} ${r['sourceVoucherNumber'] ?? ''}'
                  .trim(),
              '${r['currency'] ?? baseCurrencyCode(data)}',
              '${r['exchangeRate'] ?? 1}',
              '${line['foreignUnitPrice'] ?? ''}',
              '${line['foreignDiscount'] ?? ''}',
              '${line['foreignTax'] ?? ''}',
              '${line['foreignAmount'] ?? ''}',
              '${r['foreignPaid'] ?? ''}',
            ],
      ];
    }
    final headers = switch (kind) {
      'costCenters' => ['Cost centre', 'Category', 'Status'],
      'costCategories' => ['Category'],
      'bankStatementRows' => [
        'Date',
        'Description',
        'Reference',
        'Amount',
        'Balance',
        'Status',
        'Matched journal',
        'Source statement',
      ],
      'payments' => [
        'Reference',
        'Contact',
        'Type',
        'Amount',
        'Date',
        'Note',
        'Unallocated',
        'Record source',
        'Currency',
        'Exchange rate to base',
        'Foreign amount',
        'Foreign unallocated',
        'Realized FX gain/loss',
      ],
      'interestCharges' => [
        'Reference',
        'Contact',
        'Type',
        'Source invoice',
        'Amount',
        'Paid',
        'Outstanding',
        'Date',
        'Due date',
        'Status',
        'Created by',
      ],
      'interestLedgerCharges' => [
        'Reference',
        'Ledger',
        'Amount',
        'Balance at posting',
        'Interest through',
        'Compound',
        'Date',
        'Created by',
      ],
      'expenses' => ['Category', 'Amount', 'Date', 'Note'],
      'returns' => [
        'Number',
        'Original',
        'Contact',
        'Kind',
        'Amount in base',
        'Date',
        'Currency',
        'Exchange rate to base',
        'Foreign amount',
      ],
      'stockMovements' => [
        'Date',
        'Product',
        'Type',
        'Quantity',
        'Before',
        'After',
        'Reference',
        'User',
      ],
      _ => [
        'Date',
        'Contact',
        'Type',
        'Template',
        'Recipient',
        'Status',
        'Message ID',
      ],
    };
    final records = (data[kind] as List).cast<Map>();
    return [
      headers,
      for (final r in records.where((record) {
        final date = kind == 'whatsappQueue'
            ? record['createdAt']
            : record['date'];
        return _withinReportRange(date, from, through);
      }))
        switch (kind) {
          'costCenters' => [
            '${r['name']}',
            '${(data['costCategories'] as List? ?? const []).whereType<Map>().where((category) => category['id'] == r['categoryId']).firstOrNull?['name'] ?? ''}',
            r['active'] == false ? 'Inactive' : 'Active',
          ],
          'costCategories' => ['${r['name']}'],
          'payments' => [
            '${r['sourceVoucherNumber'] ?? r['reference'] ?? ''}',
            '${r['contact']}',
            '${r['type']}',
            '${r['amount']}',
            '${r['date']}',
            '${r['note']}',
            '${r['unallocated'] ?? 0}',
            (r['legacyImported'] == true
                ? '${r['legacySource'] ?? 'Imported history'}'
                : 'Aangan'),
            '${r['currency'] ?? baseCurrencyCode(data)}',
            '${r['exchangeRate'] ?? 1}',
            '${r['foreignAmount'] ?? ''}',
            '${r['foreignUnallocated'] ?? ''}',
            '${r['realizedFxGain'] ?? ''}',
          ],
          'interestCharges' => [
            '${r['number']}',
            '${r['contact']}',
            '${r['contactType']}',
            '${r['sourceInvoiceNumber'] ?? r['sourceAccount'] ?? ''}',
            '${r['amount']}',
            '${r['paid'] ?? 0}',
            _money(_number(r['amount']) - _number(r['paid'])),
            '${r['date']}',
            '${r['dueDate']}',
            '${r['status']}',
            '${r['createdBy'] ?? ''}',
          ],
          'interestLedgerCharges' => [
            '${r['number']}',
            '${r['account']}',
            '${r['amount']}',
            '${r['balance']}',
            '${r['periodThrough']}',
            r['compound'] == true ? 'Yes' : 'No',
            '${r['date']}',
            '${r['createdBy'] ?? ''}',
          ],
          'expenses' => [
            '${r['category']}',
            '${r['amount']}',
            '${r['date']}',
            '${r['note']}',
          ],
          'returns' => [
            '${r['number']}',
            '${r['originalNumber']}',
            '${r['contact']}',
            '${r['kind']}',
            '${r['amount']}',
            '${r['date']}',
            '${r['currency'] ?? baseCurrencyCode(data)}',
            '${r['exchangeRate'] ?? 1}',
            '${r['foreignAmount'] ?? ''}',
          ],
          'stockMovements' => [
            '${r['date']}',
            '${r['product']}',
            '${r['type']}',
            '${r['quantity']}',
            '${r['before']}',
            '${r['after']}',
            '${r['reference']}',
            '${r['user']}',
          ],
          _ => [
            '${r['createdAt']}',
            '${r['contact']}',
            '${r['type']}',
            '${r['template']}',
            '${r['recipient']}',
            '${r['status']}',
            '${r['messageId'] ?? ''}',
          ],
        },
    ];
  }

  String _csvCell(String value) {
    final trimmed = value.trimLeft();
    final dangerousFormula =
        RegExp(r'^[=+@]').hasMatch(trimmed) ||
        (trimmed.startsWith('-') && double.tryParse(trimmed) == null);
    final safe = dangerousFormula ? "'$value" : value;
    return '"${safe.replaceAll('"', '""')}"';
  }

  void _notice(String message) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
  );
}
