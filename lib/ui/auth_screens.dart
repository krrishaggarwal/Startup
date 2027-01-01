part of '../main.dart';

class FirstUserPage extends StatefulWidget {
  const FirstUserPage({super.key, required this.onCreate});
  final Future<void> Function(String, String) onCreate;
  @override
  State<FirstUserPage> createState() => _FirstUserPageState();
}

class _FirstUserPageState extends State<FirstUserPage> {
  final username = TextEditingController();
  final password = TextEditingController();
  String error = '';
  bool busy = false;

  @override
  Widget build(BuildContext context) => _AuthCard(
    title: 'Create the owner login',
    subtitle:
        'Your existing business file is open. Add a password before using it.',
    children: [
      TextField(
        controller: username,
        decoration: const InputDecoration(labelText: 'Login name'),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: password,
        obscureText: true,
        onSubmitted: (_) => submit(),
        decoration: const InputDecoration(
          labelText: 'Password',
          helperText: 'At least 8 characters',
        ),
      ),
      if (error.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(error, style: const TextStyle(color: Colors.red)),
        ),
      const SizedBox(height: 18),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: busy ? null : submit,
          child: busy
              ? const CircularProgressIndicator()
              : const Text('Secure workspace'),
        ),
      ),
    ],
  );

  Future<void> submit() async {
    if (busy) return;
    if (username.text.trim().isEmpty || password.text.length < 8) {
      setState(
        () => error =
            'Enter a login name and a password with at least 8 characters.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await widget.onCreate(username.text.trim(), password.text);
    } catch (e) {
      if (!mounted) return;
      setState(() => error = 'Could not save the account: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({
    super.key,
    required this.users,
    required this.onLogin,
    required this.onReset,
  });
  final List users;
  final Future<void> Function(String, String) onLogin;
  final Future<void> Function() onReset;
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class InstalledKeyRecoveryPage extends StatelessWidget {
  const InstalledKeyRecoveryPage({
    super.key,
    required this.error,
    required this.onOpenPortable,
  });

  final String error;
  final VoidCallback onOpenPortable;

  @override
  Widget build(BuildContext context) => _AuthCard(
    title: 'Workspace key unavailable',
    subtitle: 'The encrypted installed workspace is still on this PC, but its key is missing from Windows secure storage. Aangan cannot decrypt it without that key. Restore the key from your Windows profile backup, or open a portable workspace copy from another drive.',
    children: [
      if (error.isNotEmpty) ...[
        Text(error, style: const TextStyle(color: Colors.red)),
        const SizedBox(height: 12),
      ],
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: onOpenPortable,
          icon: const Icon(Icons.usb_outlined),
          label: const Text('Open a portable workspace copy'),
        ),
      ),
    ],
  );
}

class _LoginPageState extends State<LoginPage> {
  final username = TextEditingController();
  final password = TextEditingController();
  String error = '';
  bool busy = false;

  @override
  Widget build(BuildContext context) => _AuthCard(
    title: 'Welcome back',
    subtitle: 'Sign in to your workspace',
    children: [
      TextField(
        controller: username,
        decoration: const InputDecoration(labelText: 'Login name'),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: password,
        obscureText: true,
        onSubmitted: (_) => submit(),
        decoration: const InputDecoration(labelText: 'Password'),
      ),
      if (error.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(error, style: const TextStyle(color: Colors.red)),
        ),
      const SizedBox(height: 18),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: busy ? null : submit,
          child: busy
              ? const CircularProgressIndicator()
              : const Text('Sign in'),
        ),
      ),
      const SizedBox(height: 8),
      Center(
        child: TextButton.icon(
          onPressed: busy ? null : widget.onReset,
          icon: const Icon(Icons.delete_outline),
          label: const Text('Forgot login? Delete workspace and start again'),
        ),
      ),
    ],
  );

  Future<void> submit() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await widget.onLogin(username.text, password.text);
    } catch (_) {
      if (!mounted) return;
      setState(() => error = 'Login name or password is incorrect.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

class _AuthCard extends StatelessWidget {
  const _AuthCard({
    required this.title,
    required this.subtitle,
    required this.children,
  });
  final String title, subtitle;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Container(
        width: 440,
        padding: const EdgeInsets.all(30),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: line),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                CircleAvatar(
                  backgroundColor: green,
                  child: Icon(Icons.spa_outlined, color: Colors.white),
                ),
                SizedBox(width: 12),
                Text(
                  'Aangan',
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.bold,
                    color: ink,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Text(
              title,
              style: const TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.bold,
                color: ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(subtitle, style: const TextStyle(color: muted)),
            const SizedBox(height: 20),
            ...children,
          ],
        ),
      ),
    ),
  );
}

class UnlockPage extends StatefulWidget {
  const UnlockPage({
    super.key,
    required this.path,
    required this.onUnlock,
    required this.onReset,
    required this.error,
  });
  final String path;
  final Future<void> Function(String) onUnlock;
  final Future<void> Function() onReset;
  final String error;
  @override
  State<UnlockPage> createState() => _UnlockPageState();
}

class _UnlockPageState extends State<UnlockPage> {
  final password = TextEditingController();
  String error = '';
  bool busy = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Container(
        width: 440,
        padding: const EdgeInsets.all(30),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: line),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Unlock your portable workspace',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: ink,
              ),
            ),
            const SizedBox(height: 8),
            Text(widget.path, style: const TextStyle(color: muted)),
            const SizedBox(height: 18),
            TextField(
              controller: password,
              obscureText: true,
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(
                labelText: 'Portable data password',
              ),
            ),
            if (error.isNotEmpty || widget.error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  error.isNotEmpty ? error : widget.error,
                  style: const TextStyle(color: Colors.red),
                ),
              ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: busy ? null : _submit,
                child: busy
                    ? const CircularProgressIndicator()
                    : const Text('Unlock'),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton.icon(
                onPressed: busy ? null : widget.onReset,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Forgot password? Delete workspace'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  Future<void> _submit() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await widget.onUnlock(password.text);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => error =
            'Could not unlock. Check the drive and password, then try again.',
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

class SetupPage extends StatefulWidget {
  const SetupPage({
    super.key,
    required this.error,
    required this.onComplete,
    required this.onOpenPortable,
  });
  final String error;
  final Future<void> Function(
    Map<String, dynamic>,
    String,
    String,
    String,
    String,
  )
  onComplete;
  final Future<void> Function(String, String) onOpenPortable;
  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  final name = TextEditingController();
  final owner = TextEditingController();
  final ownerUsername = TextEditingController(text: 'owner');
  final phone = TextEditingController();
  final address = TextEditingController();
  final location = TextEditingController();
  final pincode = TextEditingController();
  final gstin = TextEditingController();
  final gstState = TextEditingController();
  final financialYearStart = TextEditingController(text: '4');
  final portable = TextEditingController();
  final password = TextEditingController();
  final portablePasswordConfirmation = TextEditingController();
  final loginPassword = TextEditingController();
  final loginPasswordConfirmation = TextEditingController();
  final whatsAppPhoneNumberId = TextEditingController();
  final whatsAppAccessToken = TextEditingController();
  final whatsAppApiVersion = TextEditingController(text: 'v26.0');
  final whatsAppLanguage = TextEditingController(text: 'en');
  final whatsAppDueTemplate = TextEditingController(text: 'payment_reminder');
  final whatsAppOverdueTemplate = TextEditingController(
    text: 'payment_reminder',
  );
  final whatsAppReorderTemplate = TextEditingController(text: 'stock_reorder');
  final dueReminderDay = TextEditingController(text: '1');
  final dueReminderTime = TextEditingController(text: '09:00');
  final dueReminderAt = TextEditingController();
  final overdueReminderDay = TextEditingController(text: '1');
  final overdueReminderTime = TextEditingController(text: '09:00');
  final overdueReminderAt = TextEditingController();
  String? seedImportPath;
  String seedImportType = 'Products';
  String mode = 'Installed';
  String currency = 'INR';
  String dueReminderMode = 'Weekly';
  String overdueReminderMode = 'Disabled';
  bool configureWhatsApp = false;
  bool verifyingWhatsApp = false;
  String whatsAppConnectionStatus = '';
  bool saving = false;
  String error = '';

  @override
  void dispose() {
    for (final controller in [
      name,
      owner,
      ownerUsername,
      phone,
      address,
      location,
      pincode,
      gstin,
      gstState,
      financialYearStart,
      portable,
      password,
      portablePasswordConfirmation,
      loginPassword,
      loginPasswordConfirmation,
      whatsAppPhoneNumberId,
      whatsAppAccessToken,
      whatsAppApiVersion,
      whatsAppLanguage,
      whatsAppDueTemplate,
      whatsAppOverdueTemplate,
      whatsAppReorderTemplate,
      dueReminderDay,
      dueReminderTime,
      dueReminderAt,
      overdueReminderDay,
      overdueReminderTime,
      overdueReminderAt,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _verifyWhatsAppConnection() async {
    final validation = validateWhatsAppSetup(
      enabled: true,
      apiVersion: whatsAppApiVersion.text,
      phoneNumberId: whatsAppPhoneNumberId.text,
      accessToken: whatsAppAccessToken.text,
      language: whatsAppLanguage.text,
      dueTemplate: whatsAppDueTemplate.text,
      overdueTemplate: whatsAppOverdueTemplate.text,
      reorderTemplate: whatsAppReorderTemplate.text,
    );
    if (validation != null) {
      setState(() => whatsAppConnectionStatus = validation);
      return;
    }
    if (whatsAppPhoneNumberId.text.trim().isEmpty ||
        whatsAppAccessToken.text.trim().isEmpty) {
      setState(
        () => whatsAppConnectionStatus = 'Enter the phone number ID and access token to verify the connection.',
      );
      return;
    }
    setState(() {
      verifyingWhatsApp = true;
      whatsAppConnectionStatus = '';
    });
    try {
      final result = await const WhatsAppCloudApi().verifyConnection(
        apiVersion: whatsAppApiVersion.text,
        phoneNumberId: whatsAppPhoneNumberId.text,
        accessToken: whatsAppAccessToken.text,
      );
      if (!mounted) return;
      setState(
        () => whatsAppConnectionStatus =
            'Connected${result['displayPhoneNumber']!.isEmpty ? '' : ' · ${result['displayPhoneNumber']}'}${result['verifiedName']!.isEmpty ? '' : ' · ${result['verifiedName']}'}',
      );
    } catch (failure) {
      if (!mounted) return;
      setState(
        () => whatsAppConnectionStatus =
            'Connection check failed: ${failure is WhatsAppApiException
                ? failure.message
                : failure is FormatException
                ? failure.message
                : 'Check the network and API details.'}',
      );
    } finally {
      if (mounted) setState(() => verifyingWhatsApp = false);
    }
  }

  Future<void> _choosePortableFolder() async {
    final selected = await getDirectoryPath(
      confirmButtonText: 'Choose external drive folder',
    );
    if (selected == null || !mounted) return;
    if (!await isExternalWindowsStoragePath(selected)) {
      setState(() {
        error = 'Choose a removable or USB-connected external drive for Portable mode.';
      });
      return;
    }
    final host = await getApplicationSupportDirectory();
    if (await isPortableWorkspaceOnHostVolume(
      workspacePath: selected,
      hostAppDataPath: host.path,
    )) {
      setState(() {
        error = 'Choose a folder on a different drive from this PC’s app-data drive.';
      });
      return;
    }
    setState(() {
      portable.text = selected;
      error = '';
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: const BorderSide(color: line),
            ),
            child: Padding(
              padding: const EdgeInsets.all(34),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: green,
                        child: Icon(Icons.spa_outlined, color: Colors.white),
                      ),
                      SizedBox(width: 12),
                      Text(
                        'Aangan',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: ink,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  const Text(
                    'A calmer way to run your business',
                    style: TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.bold,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Start with a few details. Your records stay on your device and are encrypted.',
                    style: TextStyle(color: muted, height: 1.5),
                  ),
                  const SizedBox(height: 26),
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(
                      labelText: 'Business name *',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: owner,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Owner name *',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: ownerUsername,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      labelText: 'Owner login name *',
                      helperText: 'You will use this name when you sign in.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: phone,
                          decoration: const InputDecoration(labelText: 'Phone'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: gstin,
                          decoration: const InputDecoration(labelText: 'GSTIN'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: currency,
                    decoration: const InputDecoration(labelText: 'Currency'),
                    items: const [
                      DropdownMenuItem(
                        value: 'INR',
                        child: Text('INR · Indian Rupee'),
                      ),
                      DropdownMenuItem(
                        value: 'USD',
                        child: Text('USD · US Dollar'),
                      ),
                      DropdownMenuItem(
                        value: 'GBP',
                        child: Text('GBP · British Pound'),
                      ),
                      DropdownMenuItem(value: 'EUR', child: Text('EUR · Euro')),
                    ],
                    onChanged: (value) =>
                        setState(() => currency = value ?? 'INR'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: gstState,
                          decoration: const InputDecoration(
                            labelText: 'GST state code (e.g. 07)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: financialYearStart,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Financial year start month (1–12)',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: address,
                    decoration: const InputDecoration(
                      labelText: 'Business address',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: location,
                          decoration: const InputDecoration(
                            labelText: 'Business city/location',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: pincode,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Business PIN code',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    initiallyExpanded: false,
                    leading: const Icon(
                      Icons.file_download_outlined,
                      color: green,
                    ),
                    title: const Text('Import existing records (optional)'),
                    subtitle: Text(
                      seedImportPath == null
                          ? 'Products, contacts, spreadsheet history, or Tally history'
                          : seedImportPath!.split(Platform.pathSeparator).last,
                    ),
                    childrenPadding: const EdgeInsets.only(bottom: 10),
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: seedImportType,
                        decoration: const InputDecoration(
                          labelText: 'Import type',
                        ),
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
                                  (value) => DropdownMenuItem(
                                    value: value,
                                    child: Text(value),
                                  ),
                                )
                                .toList(),
                        onChanged: (value) => setState(() {
                          seedImportType = value ?? 'Products';
                          seedImportPath = null;
                        }),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final isTallyVoucher = seedImportType.startsWith(
                            'Tally ',
                          );
                          final isTabularHistory = seedImportType.startsWith(
                            'CSV/Excel ',
                          );
                          final files = await openFiles(
                            acceptedTypeGroups: [
                              XTypeGroup(
                                label: isTallyVoucher
                                    ? 'Tally XML voucher export'
                                    : isTabularHistory
                                    ? 'CSV or Excel transaction history'
                                    : 'CSV, Excel, or Tally XML master file',
                                extensions: isTallyVoucher
                                    ? ['xml']
                                    : isTabularHistory
                                    ? ['csv', 'xlsx', 'xls']
                                    : ['csv', 'xlsx', 'xls', 'xml'],
                              ),
                            ],
                          );
                          if (files.isNotEmpty && mounted) {
                            setState(() => seedImportPath = files.first.path);
                          }
                        },
                        icon: const Icon(Icons.upload_file_outlined),
                        label: Text(
                          seedImportPath == null
                              ? seedImportType.startsWith('Tally ')
                                    ? 'Choose Tally XML file'
                                    : 'Choose CSV, Excel, or Tally XML file'
                              : 'Selected: ${seedImportPath!.split(Platform.pathSeparator).last}',
                        ),
                      ),
                      if (seedImportType.startsWith('Tally '))
                        const Padding(
                          padding: EdgeInsets.only(left: 12, top: 2),
                          child: Text(
                            'Tally vouchers are imported as historical reference; they do not replay current stock or balances.',
                            style: TextStyle(color: muted, height: 1.4),
                          ),
                        ),
                    ],
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: configureWhatsApp,
                    onChanged: (value) =>
                        setState(() => configureWhatsApp = value ?? false),
                    title: const Text(
                      'Configure WhatsApp connection and reminders (optional)',
                    ),
                    subtitle: const Text(
                      'Credentials and schedules are stored in your encrypted workspace.',
                    ),
                  ),
                  if (configureWhatsApp) ...[
                    TextField(
                      controller: whatsAppApiVersion,
                      decoration: const InputDecoration(
                        labelText: 'Meta Graph API version',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: whatsAppPhoneNumberId,
                      decoration: const InputDecoration(
                        labelText: 'WhatsApp phone number ID',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: whatsAppAccessToken,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'WhatsApp access token',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: whatsAppLanguage,
                      decoration: const InputDecoration(
                        labelText: 'Approved template language (e.g. en)',
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.only(left: 12, top: 4),
                      child: Text(
                        'Use the exact template names approved in WhatsApp Manager. The example names below can be changed.',
                        style: TextStyle(color: muted, height: 1.4),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: whatsAppDueTemplate,
                      decoration: const InputDecoration(
                        labelText: 'Approved customer-balance template',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: whatsAppOverdueTemplate,
                      decoration: const InputDecoration(
                        labelText: 'Approved overdue template',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: whatsAppReorderTemplate,
                      decoration: const InputDecoration(
                        labelText: 'Approved supplier reorder template',
                      ),
                    ),
                    const SizedBox(height: 4),
                    TextButton.icon(
                      onPressed: saving || verifyingWhatsApp
                          ? null
                          : _verifyWhatsAppConnection,
                      icon: verifyingWhatsApp
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.wifi_tethering_outlined),
                      label: Text(
                        verifyingWhatsApp
                            ? 'Checking connection…'
                            : 'Test WhatsApp connection',
                      ),
                    ),
                    if (whatsAppConnectionStatus.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: Text(
                          whatsAppConnectionStatus,
                          style: TextStyle(
                            color:
                                whatsAppConnectionStatus.startsWith('Connected')
                                ? green
                                : muted,
                            height: 1.4,
                          ),
                        ),
                      ),
                    if (seedImportType.startsWith('CSV/Excel '))
                      const Padding(
                        padding: EdgeInsets.only(left: 12, top: 2),
                        child: Text(
                          'Historical rows are archived for reference. They do not replay stock, balances, payments, or accounting.',
                          style: TextStyle(color: muted, height: 1.4),
                        ),
                      ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      initialValue: dueReminderMode,
                      decoration: const InputDecoration(
                        labelText: 'Customer balance reminder schedule',
                      ),
                      items: const ['Weekly', 'One-time', 'Disabled']
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(value),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          setState(() => dueReminderMode = value ?? 'Weekly'),
                    ),
                    if (dueReminderMode == 'Weekly') ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: dueReminderDay,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Weekday (1=Mon … 7=Sun)',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: dueReminderTime,
                              decoration: const InputDecoration(
                                labelText: 'Local time (HH:MM)',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (dueReminderMode == 'One-time') ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: dueReminderAt,
                        decoration: const InputDecoration(
                          labelText: 'Local date/time (YYYY-MM-DD HH:MM)',
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      initialValue: overdueReminderMode,
                      decoration: const InputDecoration(
                        labelText: 'Overdue invoice reminder schedule',
                      ),
                      items: const ['Disabled', 'Weekly', 'One-time']
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(value),
                            ),
                          )
                          .toList(),
                      onChanged: (value) => setState(
                        () => overdueReminderMode = value ?? 'Disabled',
                      ),
                    ),
                    if (overdueReminderMode == 'Weekly') ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: overdueReminderDay,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Weekday (1=Mon … 7=Sun)',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: overdueReminderTime,
                              decoration: const InputDecoration(
                                labelText: 'Local time (HH:MM)',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (overdueReminderMode == 'One-time') ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: overdueReminderAt,
                        decoration: const InputDecoration(
                          labelText: 'Local date/time (YYYY-MM-DD HH:MM)',
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                  ],
                  if (!configureWhatsApp)
                    const Padding(
                      padding: EdgeInsets.only(left: 12, bottom: 4),
                      child: Text(
                        'Default schedule: customer balance reminders weekly on Monday at 09:00; overdue reminders are off. You can change both later in Settings.',
                        style: TextStyle(color: muted, height: 1.4),
                      ),
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: loginPassword,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Owner login password (8+ characters)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: loginPasswordConfirmation,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Confirm owner login password',
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Where should your data live?',
                    style: TextStyle(fontWeight: FontWeight.w600, color: ink),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'Installed',
                        label: Text('Installed · This PC'),
                        icon: Icon(Icons.computer_outlined),
                      ),
                      ButtonSegment(
                        value: 'Portable',
                        label: Text('Portable · External drive'),
                        icon: Icon(Icons.usb_outlined),
                      ),
                    ],
                    selected: {mode},
                    onSelectionChanged: (v) => setState(() => mode = v.first),
                  ),
                  if (mode == 'Portable') ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: portable,
                      readOnly: true,
                      decoration: const InputDecoration(
                        labelText: 'Portable workspace folder',
                        hintText: 'Choose a folder on another drive',
                        suffixIcon: Icon(Icons.folder_open_outlined),
                      ),
                      onTap: _choosePortableFolder,
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: saving ? null : _choosePortableFolder,
                        icon: const Icon(Icons.folder_open_outlined),
                        label: const Text('Choose external drive folder'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: password,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Portable data password',
                        helperText: 'Keep this password safe; it unlocks the data on other PCs.',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: portablePasswordConfirmation,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Confirm portable data password',
                      ),
                    ),
                  ],
                  if (error.isNotEmpty || widget.error.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      error.isNotEmpty ? error : widget.error,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ],
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: FilledButton(
                      onPressed: saving
                          ? null
                          : () async {
                              final detailsError = validateOnboardingDetails(
                                businessName: name.text,
                                ownerName: owner.text,
                                ownerUsername: ownerUsername.text,
                                phone: phone.text,
                                gstin: gstin.text,
                                gstState: gstState.text,
                                pincode: pincode.text,
                                currency: currency,
                                financialYearStart: financialYearStart.text,
                                ownerPassword: loginPassword.text,
                                ownerPasswordConfirmation:
                                    loginPasswordConfirmation.text,
                                storageMode: mode,
                                portablePath: portable.text,
                                portablePassword: password.text,
                                portablePasswordConfirmation:
                                    portablePasswordConfirmation.text,
                              );
                              if (detailsError != null) {
                                setState(() => error = detailsError);
                                return;
                              }
                              final whatsAppError = validateWhatsAppSetup(
                                enabled: configureWhatsApp,
                                apiVersion: whatsAppApiVersion.text,
                                phoneNumberId: whatsAppPhoneNumberId.text,
                                accessToken: whatsAppAccessToken.text,
                                language: whatsAppLanguage.text,
                                dueTemplate: whatsAppDueTemplate.text,
                                overdueTemplate: whatsAppOverdueTemplate.text,
                                reorderTemplate: whatsAppReorderTemplate.text,
                              );
                              if (whatsAppError != null) {
                                setState(() => error = whatsAppError);
                                return;
                              }
                              final Map<String, dynamic> customerSchedule;
                              final Map<String, dynamic> overdueSchedule;
                              try {
                                customerSchedule =
                                    buildOnboardingReminderSchedule(
                                      mode: dueReminderMode,
                                      dayText: dueReminderDay.text,
                                      time: dueReminderTime.text,
                                      dateTimeText: dueReminderAt.text,
                                    );
                                overdueSchedule =
                                    buildOnboardingReminderSchedule(
                                      mode: overdueReminderMode,
                                      dayText: overdueReminderDay.text,
                                      time: overdueReminderTime.text,
                                      dateTimeText: overdueReminderAt.text,
                                    );
                              } on FormatException catch (failure) {
                                setState(() => error = failure.message);
                                return;
                              }
                              final whatsappSetup = <String, dynamic>{
                                'apiVersion': configureWhatsApp
                                    ? (whatsAppApiVersion.text.trim().isEmpty
                                          ? 'v26.0'
                                          : whatsAppApiVersion.text.trim())
                                    : '',
                                'phoneNumberId': configureWhatsApp
                                    ? whatsAppPhoneNumberId.text.trim()
                                    : '',
                                'accessToken': configureWhatsApp
                                    ? whatsAppAccessToken.text.trim()
                                    : '',
                                'language': configureWhatsApp
                                    ? (whatsAppLanguage.text.trim().isEmpty
                                          ? 'en'
                                          : whatsAppLanguage.text.trim())
                                    : 'en',
                                'dueTemplate': whatsAppDueTemplate.text.trim(),
                                'overdueTemplate':
                                    whatsAppOverdueTemplate.text.trim().isEmpty
                                    ? whatsAppDueTemplate.text.trim()
                                    : whatsAppOverdueTemplate.text.trim(),
                                'reorderTemplate': whatsAppReorderTemplate.text
                                    .trim(),
                                'reminderMode': dueReminderMode,
                                'reminderDay': customerSchedule['day'],
                                'reminderTime': customerSchedule['time'],
                                'reminderAt': customerSchedule['at'],
                                'reminderSchedules': {
                                  'customerDue': customerSchedule,
                                  'overdue': overdueSchedule,
                                },
                                'updatedAt': DateTime.now().toIso8601String(),
                              };
                              setState(() {
                                saving = true;
                                error = '';
                              });
                              try {
                                await widget.onComplete(
                                  {
                                    'name': name.text.trim(),
                                    'owner': owner.text.trim(),
                                    '_ownerUsername': ownerUsername.text.trim(),
                                    'phone': phone.text.trim(),
                                    'address': address.text.trim(),
                                    'location': location.text.trim(),
                                    'pincode': pincode.text.trim(),
                                    'gstin': gstin.text.trim().toUpperCase(),
                                    'gstState': gstState.text.trim().isNotEmpty
                                        ? gstState.text.trim()
                                        : gstin.text.trim().length >= 2
                                        ? gstin.text.trim().substring(0, 2)
                                        : '',
                                    'currency': currency,
                                    'financialYearStart': int.parse(
                                      financialYearStart.text.trim(),
                                    ),
                                    '_whatsappSettings': whatsappSetup,
                                    if (seedImportPath != null)
                                      '_seedImportPath': seedImportPath,
                                    if (seedImportPath != null)
                                      '_seedImportType': seedImportType,
                                  },
                                  mode,
                                  portable.text,
                                  password.text,
                                  loginPassword.text,
                                );
                              } catch (e) {
                                if (mounted) {
                                  setState(
                                    () => error = e.toString().replaceFirst(
                                      'Exception: ',
                                      '',
                                    ),
                                  );
                                }
                              } finally {
                                if (mounted) setState(() => saving = false);
                              }
                            },
                      child: saving
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Create my workspace'),
                    ),
                  ),
                  if (mode == 'Portable') ...[
                    const SizedBox(height: 9),
                    SizedBox(
                      width: double.infinity,
                      child: TextButton(
                        onPressed: saving
                            ? null
                            : () async {
                                if (portable.text.trim().isEmpty ||
                                    password.text.isEmpty) {
                                  setState(
                                    () => error = 'Enter the drive folder and its password.',
                                  );
                                  return;
                                }
                                setState(() {
                                  saving = true;
                                  error = '';
                                });
                                try {
                                  await widget.onOpenPortable(
                                    portable.text.trim(),
                                    password.text,
                                  );
                                } catch (_) {
                                  setState(
                                    () => error = 'Could not open that workspace. Check the drive and password.',
                                  );
                                } finally {
                                  if (mounted) setState(() => saving = false);
                                }
                              },
                        child: const Text(
                          'Open an existing portable workspace',
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
