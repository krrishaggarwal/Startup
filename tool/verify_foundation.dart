import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:startup_app/core/business_store.dart';
import 'package:startup_app/core/access.dart';
import 'package:startup_app/core/security.dart';
import 'package:startup_app/core/insights.dart';
import 'package:startup_app/core/transactions.dart';
import 'package:startup_app/core/portable_paths.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void expectFormatError(void Function() action, String message) {
  try {
    action();
  } on FormatException {
    return;
  }
  throw StateError(message);
}

Future<void> main() async {
  final baseline = <String, dynamic>{
    'business': {'name': 'Test business'},
    'users': <dynamic>[],
    'products': [
      {
        'id': 'p1',
        'name': 'Rice',
        'stock': 10.0,
        'unit': 'kg',
        'tax': 5.0,
        'cost': 50.0,
      },
      {
        'id': 'p2',
        'name': 'Dal',
        'stock': 5.0,
        'unit': 'kg',
        'tax': 12.0,
        'cost': 20.0,
      },
    ],
    'contacts': [
      {'id': 'c1', 'name': 'Buyer', 'type': 'Customer', 'balance': 25.0},
      {'id': 's1', 'name': 'Supplier', 'type': 'Supplier', 'balance': -100.0},
    ],
    'sales': <dynamic>[],
    'purchases': <dynamic>[],
    'payments': <dynamic>[],
    'expenses': <dynamic>[],
    'audit': <dynamic>[],
    'ewayBills': <dynamic>[],
    'irnResponses': <dynamic>[],
    'legacyVoucherHistory': <dynamic>[],
    'settings': {
      'whatsapp': {'accessToken': 'test-token-that-must-remain-encrypted'},
    },
  };
  final at = DateTime.utc(2026, 10, 22);
  final loginSalt = randomBytes(16);
  final loginHash = hashUserPassword('correct horse battery staple', loginSalt);
  check(
    verifyUserPassword(
      'correct horse battery staple',
      base64Encode(loginSalt),
      loginHash,
    ),
    'Correct user password was rejected.',
  );
  check(
    !verifyUserPassword('wrong password', base64Encode(loginSalt), loginHash),
    'Incorrect user password was accepted.',
  );
  check(
    canRole('Cashier', 'sales') && !canRole('Cashier', 'reports'),
    'Cashier permissions are incorrect.',
  );
  check(
    !canRole('Cashier', 'purchases') &&
        !canRole('Cashier', 'editProducts') &&
        !canRole('Cashier', 'editContacts') &&
        canRole('Inventory staff', 'purchases') &&
        canRole('Inventory staff', 'editProducts') &&
        !canRole('Inventory staff', 'editContacts'),
    'Role permissions do not match available dashboard quick actions.',
  );
  check(
    canRole('Owner', 'reports') &&
        canRole('Manager', 'reports') &&
        !canRole('Inventory staff', 'reports'),
    'Financial report access is not restricted to management roles.',
  );
  check(
    canRole('Inventory staff', 'purchases') &&
        !canRole('Inventory staff', 'payments'),
    'Inventory role permissions are incorrect.',
  );
  final roleOverrides = <String, dynamic>{
    'Cashier': ['dashboard', 'sales', 'reports', 'users'],
    'Inventory staff': ['dashboard', 'products', 'editProducts'],
  };
  check(
    canRole('Cashier', 'reports', overrides: roleOverrides) &&
        !canRole('Cashier', 'contacts', overrides: roleOverrides) &&
        !canRole('Cashier', 'users', overrides: roleOverrides),
    'Saved role access overrides were ignored or granted user administration.',
  );
  check(
    canRole('Owner', 'users', overrides: const {'Owner': <String>[]}) &&
        canRole('Owner', 'reports', overrides: const {'Owner': <String>[]}),
    'Owner access was incorrectly customizable.',
  );

  final sale = createTransaction(
    baseline,
    TransactionInput(
      kind: 'sale',
      contactId: 'c1',
      productId: 'p1',
      quantity: 2,
      unitPrice: 100,
      paid: 50,
      paymentMode: 'Cash',
      createdAt: at,
      actor: 'Owner',
      eCommerceGstin: '27ABCDE1234F1Z5',
      eCommerceLiability: 'TCS',
    ),
  );
  check(sale.number == 'INV-0001', 'Sale numbering failed.');
  check(
    sale.data['sales'][0]['eCommerceGstin'] == '27ABCDE1234F1Z5' &&
        sale.data['sales'][0]['eCommerceLiability'] == 'TCS',
    'E-commerce operator details were not retained on the sale.',
  );
  check(
    sale.total == 210 && sale.tax == 10,
    'Sale tax/total calculation failed.',
  );
  check(
    (sale.data['sales'][0]['items'] as List).first['gstTreatment'] == 'Taxable',
    'Taxable supply treatment was not copied to the saved invoice line.',
  );
  check(sale.data['products'][0]['stock'] == 8, 'Sale stock deduction failed.');
  check(
    sale.data['contacts'][0]['balance'] == 185,
    'Customer balance update failed.',
  );
  check(
    sale.data['payments'][0]['amount'] == 50,
    'Sale payment record missing.',
  );
  final saleAudit = sale.data['audit'][0] as Map;
  final saleChanges = (saleAudit['changes'] as List).cast<String>();
  check(
    saleAudit['user'] == 'Owner' &&
        saleAudit['at'] == at.toIso8601String() &&
        saleChanges.contains('sales records: 1 added') &&
        saleChanges.contains('products fields changed: [stock]') &&
        saleChanges.contains('contacts fields changed: [balance]'),
    'Sale audit did not retain user, time, or changed records/fields.',
  );
  check(
    (sale.data['stockMovements'] as List).length == 1 &&
        (sale.data['journals'] as List).isNotEmpty,
    'Sale stock movement or accounting entries missing.',
  );
  final saleEntries = (sale.data['journals'][0]['entries'] as List).cast<Map>();
  check(
    saleEntries.fold<double>(0, (sum, e) => sum + (e['debit'] as num)) ==
        saleEntries.fold<double>(0, (sum, e) => sum + (e['credit'] as num)),
    'Sale journal is not balanced.',
  );
  check(
    baseline['products'][0]['stock'] == 10,
    'Transaction mutated the source snapshot.',
  );

  final roundedPaymentSale = createTransaction(
    baseline,
    TransactionInput(
      kind: 'sale',
      contactId: 'c1',
      productId: 'p1',
      quantity: 1,
      unitPrice: 100,
      paid: 1.006,
      paymentMode: 'bank',
      createdAt: at.add(const Duration(seconds: 2)),
      actor: 'Owner',
    ),
  );
  check(
    roundedPaymentSale.data['sales'][0]['paid'] == 1.01 &&
        roundedPaymentSale.data['payments'][0]['amount'] == 1.01 &&
        roundedPaymentSale.data['payments'][0]['paymentMode'] == 'Bank' &&
        (roundedPaymentSale.data['journals'][0]['entries'] as List).any(
          (entry) =>
              entry['account'] == 'Bank' &&
              entry['debit'] == 1.01 &&
              entry['credit'] == 0,
        ),
    'Invoice, payment, and journal amounts or payment mode were not normalized consistently.',
  );

  expectFormatError(
    () => createTransaction(
      baseline,
      TransactionInput(
        kind: 'sale',
        contactId: 'c1',
        productId: 'p1',
        quantity: 1,
        unitPrice: 100,
        paid: 1,
        paymentMode: 'Cheque',
        createdAt: at,
        actor: 'Owner',
      ),
    ),
    'An unsupported payment mode was accepted.',
  );
  expectFormatError(
    () => createTransaction(
      baseline,
      TransactionInput(
        kind: 'purchase',
        contactId: 's1',
        productId: 'p1',
        quantity: 10,
        unitPrice: 1e308,
        paid: 0,
        createdAt: at,
        actor: 'Owner',
      ),
    ),
    'A purchase with an overflowing line total was accepted.',
  );
  final invalidCostData = (jsonDecode(jsonEncode(baseline)) as Map)
      .cast<String, dynamic>();
  invalidCostData['products'][0]['cost'] = 1e308;
  expectFormatError(
    () => createTransaction(
      invalidCostData,
      TransactionInput(
        kind: 'sale',
        contactId: 'c1',
        productId: 'p1',
        quantity: 10,
        unitPrice: 1,
        paid: 0,
        createdAt: at,
        actor: 'Owner',
      ),
    ),
    'A sale with an overflowing inventory cost was accepted.',
  );

  final exemptData = (jsonDecode(jsonEncode(baseline)) as Map)
      .cast<String, dynamic>();
  exemptData['products'][0]['tax'] = 0;
  exemptData['products'][0]['gstTreatment'] = 'Exempt';
  final exemptSale = createTransaction(
    exemptData,
    TransactionInput(
      kind: 'sale',
      contactId: 'c1',
      productId: 'p1',
      quantity: 1,
      unitPrice: 100,
      paid: 0,
      createdAt: at.add(const Duration(seconds: 1)),
      actor: 'Owner',
    ),
  );
  check(
    exemptSale.tax == 0 &&
        (exemptSale.data['sales'][0]['items'] as List).first['gstTreatment'] ==
            'Exempt',
    'Exempt supply tax calculation or invoice treatment is incorrect.',
  );

  final purchase = createTransaction(
    baseline,
    TransactionInput(
      kind: 'purchase',
      contactId: 's1',
      productId: 'p1',
      quantity: 3,
      unitPrice: 80,
      paid: 52,
      paymentMode: 'Cash',
      createdAt: at.add(const Duration(seconds: 1)),
      actor: 'Owner',
    ),
  );
  check(purchase.number == 'PUR-0001', 'Purchase numbering failed.');
  check(
    purchase.total == 252 && purchase.tax == 12,
    'Purchase tax/total calculation failed.',
  );
  check(
    purchase.data['products'][0]['stock'] == 13,
    'Purchase stock addition failed.',
  );
  check(
    purchase.data['contacts'][1]['balance'] == -300,
    'Supplier balance update failed.',
  );
  final weightedAverage = 740 / 13;
  check(
    ((purchase.data['products'][0]['averageCost'] as num).toDouble() -
                weightedAverage)
            .abs() <
        0.000001,
    'Purchase did not update the weighted average inventory cost.',
  );
  final costedSale = createTransaction(
    purchase.data,
    TransactionInput(
      kind: 'sale',
      contactId: 'c1',
      productId: 'p1',
      quantity: 1,
      unitPrice: 100,
      paid: 0,
      createdAt: at.add(const Duration(minutes: 1)),
      actor: 'Owner',
    ),
  );
  final costedSaleLine =
      (costedSale.data['sales'][0]['items'] as List).single as Map;
  final costedSaleJournal = (costedSale.data['journals'][0]['entries'] as List)
      .cast<Map>();
  check(
    (costedSaleLine['unitCost'] as num).toDouble() == weightedAverage &&
        costedSaleJournal.any(
          (line) =>
              line['account'] == 'Cost of goods sold' && line['debit'] == 56.92,
        ),
    'Sale did not use the weighted average cost for COGS.',
  );
  final purchaseReturn = createReturn(
    source: purchase.data,
    kind: 'purchase',
    originalId: '${purchase.data['purchases'][0]['id']}',
    returnedQuantities: const {'p1': 1},
    createdAt: at.add(const Duration(minutes: 2)),
    actor: 'Owner',
  );
  final purchaseReturnJournal =
      (purchaseReturn.data['journals'][0]['entries'] as List).cast<Map>();
  final purchaseReturnDebits = purchaseReturnJournal.fold<double>(
    0,
    (sum, line) => sum + (line['debit'] as num).toDouble(),
  );
  final purchaseReturnCredits = purchaseReturnJournal.fold<double>(
    0,
    (sum, line) => sum + (line['credit'] as num).toDouble(),
  );
  check(
    purchaseReturn.data['products'][0]['stock'] == 12 &&
        ((purchaseReturn.data['products'][0]['averageCost'] as num).toDouble() -
                    weightedAverage)
                .abs() <
            0.000001 &&
        purchaseReturnJournal.any(
          (line) => line['account'] == 'Inventory' && line['credit'] == 56.92,
        ) &&
        purchaseReturnJournal.any(
          (line) =>
              line['account'] == 'Purchase price variance' &&
              line['credit'] == 23.08,
        ) &&
        purchaseReturnDebits == purchaseReturnCredits,
    'Purchase return did not reverse inventory at carrying cost and post its price variance.',
  );

  final multiLine = createTransaction(
    baseline,
    TransactionInput(
      kind: 'sale',
      contactId: 'c1',
      productId: 'p1',
      quantity: 0,
      unitPrice: 0,
      lines: const [
        TransactionLineInput(productId: 'p1', quantity: 1, unitPrice: 100),
        TransactionLineInput(
          productId: 'p2',
          quantity: 2,
          unitPrice: 50,
          discount: 5,
        ),
      ],
      paid: 0,
      createdAt: at.add(const Duration(minutes: 1)),
      actor: 'Owner',
    ),
  );
  check(
    (multiLine.data['sales'][0]['items'] as List).length == 2 &&
        multiLine.data['products'][0]['stock'] == 9 &&
        multiLine.data['products'][1]['stock'] == 3,
    'Multi-item sale did not update items and stock.',
  );
  final returnResult = createReturn(
    source: multiLine.data,
    kind: 'sale',
    originalId: multiLine.data['sales'][0]['id'],
    returnedQuantities: const {'p1': 1, 'p2': 1},
    createdAt: at.add(const Duration(minutes: 2)),
    actor: 'Owner',
  );
  check(
    returnResult.data['products'][0]['stock'] == 10 &&
        returnResult.data['products'][1]['stock'] == 4 &&
        (returnResult.data['returns'] as List).length == 1,
    'Sales return did not restore inventory and record the return.',
  );
  final returnChanges = (returnResult.data['audit'][0]['changes'] as List)
      .cast<String>();
  check(
    returnChanges.contains('returns records: 1 added') &&
        returnChanges.contains('products fields changed: [averageCost, stock]'),
    'Sales return audit did not describe its data changes.',
  );
  final legacySale = Map<String, dynamic>.from(
    multiLine.data['sales'][0] as Map,
  )..['legacyImported'] = true;
  final legacySnapshot = <String, dynamic>{
    ...multiLine.data,
    'sales': [legacySale],
  };
  expectFormatError(
    () => createReturn(
      source: legacySnapshot,
      kind: 'sale',
      originalId: '${legacySale['id']}',
      returnedQuantities: const {'p1': 1},
      createdAt: at.add(const Duration(minutes: 3)),
      actor: 'Owner',
    ),
    'An imported Tally voucher was allowed to change migrated opening stock.',
  );
  final insight = businessInsights(
    returnResult.data,
    now: at.add(const Duration(days: 1)),
  );
  final profitableProducts = insight['profitableProducts'] as List;
  check(
    profitableProducts.isNotEmpty &&
        profitableProducts.first['name'] == 'Dal' &&
        (profitableProducts.first['grossProfit'] as num).toDouble() == 27.5,
    'Product profitability did not reflect partial returns and historical cost.',
  );

  expectFormatError(
    () => createTransaction(
      baseline,
      TransactionInput(
        kind: 'sale',
        contactId: 'c1',
        productId: 'p1',
        quantity: 11,
        unitPrice: 100,
        paid: 0,
        createdAt: at,
        actor: 'Owner',
      ),
    ),
    'Overselling should be rejected.',
  );
  expectFormatError(
    () => createTransaction(
      baseline,
      TransactionInput(
        kind: 'sale',
        contactId: 's1',
        productId: 'p1',
        quantity: 1,
        unitPrice: 100,
        paid: 0,
        createdAt: at,
        actor: 'Owner',
      ),
    ),
    'A supplier should not be accepted on a sale.',
  );
  expectFormatError(
    () => createTransaction(
      baseline,
      TransactionInput(
        kind: 'sale',
        contactId: 'c1',
        productId: 'p1',
        quantity: 1,
        unitPrice: 100,
        paid: 0,
        createdAt: at,
        actor: 'Owner',
        eCommerceGstin: 'not-a-gstin',
        eCommerceLiability: 'TCS',
      ),
    ),
    'An invalid e-commerce operator GSTIN should be rejected.',
  );

  final folder = await Directory.current.createTemp('.aangan-storage-check-');
  check(
    windowsVolumeRoot(r'c:\Business\Aangan') == 'c:',
    'Portable output guard did not parse a drive volume root.',
  );
  check(
    windowsVolumeRoot(r'\\NAS\Aangan\Business') == r'\\nas\aangan',
    'Portable output guard did not parse a UNC share root.',
  );
  check(
    windowsVolumeRoot('relative\\report.csv') == null,
    'Portable output guard accepted a relative destination.',
  );
  if (Platform.isWindows) {
    final portablePathWorkspace = Directory(
      '${folder.path}${Platform.pathSeparator}portable-path-check',
    );
    await portablePathWorkspace.create();
    check(
      await isOnSameResolvedVolume(
        portablePathWorkspace,
        '${portablePathWorkspace.path}${Platform.pathSeparator}report.csv',
      ),
      'Portable output guard rejected a destination on the workspace drive.',
    );
    final unusedLetter =
        <String>[
          for (var code = 68; code <= 90; code++) String.fromCharCode(code),
        ].firstWhere(
          (letter) => !Directory('$letter:\\').existsSync(),
          orElse: () => '',
        );
    if (unusedLetter.isNotEmpty) {
      check(
        !await isOnSameResolvedVolume(
          portablePathWorkspace,
          '$unusedLetter:\\AanganGuardTest\\report.csv',
        ),
        'Portable output guard accepted a different drive.',
      );
    }
  }
  try {
    final store = BusinessStore(folder, enc.Key.fromSecureRandom(32));
    await store.save(baseline);
    final queuedStore = BusinessStore(
      Directory('${folder.path}${Platform.pathSeparator}queued-saves'),
      enc.Key.fromSecureRandom(32),
    );
    final firstQueuedSnapshot = <String, dynamic>{
      ...baseline,
      'saveQueueMarker': 'first',
    };
    final secondQueuedSnapshot = <String, dynamic>{
      ...baseline,
      'saveQueueMarker': 'second',
    };
    await Future.wait([
      queuedStore.save(firstQueuedSnapshot),
      queuedStore.save(secondQueuedSnapshot),
    ]);
    check(
      (await queuedStore.load())['saveQueueMarker'] == 'second',
      'Concurrent saves corrupted the workspace or committed out of order.',
    );
    final raw = await store.file.readAsString();
    check(
      !raw.contains('Test business') &&
          !raw.contains('test-token-that-must-remain-encrypted'),
      'Encrypted file contains clear business or WhatsApp credential text.',
    );
    final shardedData =
        jsonDecode(jsonEncode(baseline)) as Map<String, dynamic>;
    shardedData['sales'] = [
      {'id': 'sale-2026', 'date': '2026-01-01', 'amount': 20},
      {'id': 'sale-2025', 'date': '2025-12-31', 'amount': 10},
      {'id': 'sale-2026-later', 'date': '2026-01-15', 'amount': 25},
      {'id': 'sale-undated', 'amount': 5},
    ];
    shardedData['gst2bRecords'] = [
      {
        'id': 'gstr2b-1',
        'supplierGstin': '29ABCDE1234F1Z5',
        'documentNumber': 'PUR-1',
        'documentDate': '2026-09-30',
        'statementPeriod': '2026-10',
      },
    ];
    shardedData['ecommerceOperatorSupplies'] = [
      {'id': 'table15-1', 'supplyDate': '2026-10-13', 'section': 'URP2B'},
    ];
    shardedData['ewayBills'] = [
      {
        'id': 'ewaybill-draft-1',
        'invoiceId': 'sale-2026',
        'date': '2026-10-01',
        'status': 'Draft · not issued',
        'payload': {'docNo': 'INV-0001'},
      },
    ];
    shardedData['irnResponses'] = [
      {
        'id': 'irn-response-1',
        'documentCollection': 'sales',
        'documentId': 'sale-2026',
        'irn': 'a' * 64,
        'importedAt': '2026-10-11T10:00:00',
      },
    ];
    shardedData['legacyVoucherHistory'] = [
      {
        'sourceVoucherNumber': 'CN-1',
        'sourceVoucherType': 'Credit Note',
        'date': '2026-07-08',
        'amount': 56,
        'legacyImported': true,
      },
    ];
    shardedData['audit'] = List.generate(
      620,
      (index) => {
        'action': 'Record updated',
        'detail': 'Item $index',
        'user': 'Owner',
        'at': '2026-10-01T00:00:${index % 60}',
      },
    );
    await store.save(shardedData);
    final shardRoot = Directory(
      '${folder.path}${Platform.pathSeparator}shards',
    );
    final shardFiles = await shardRoot
        .list(recursive: true)
        .where((entity) => entity is File)
        .cast<File>()
        .toList();
    check(
      shardFiles.length >= 3 &&
          shardFiles.any((file) => file.path.contains('sales_2025-12.enc')) &&
          shardFiles.any((file) => file.path.contains('sales_2026-01.enc')) &&
          shardFiles.any((file) => file.path.contains('sales_undated.enc')) &&
          shardFiles.any(
            (file) => file.path.contains('gst2bRecords_2026-09.enc'),
          ) &&
          shardFiles.any(
            (file) => file.path.contains('legacyVoucherHistory_2026-07.enc'),
          ) &&
          shardFiles.any(
            (file) => file.path.contains('ewayBills_2026-10.enc'),
          ) &&
          shardFiles.any(
            (file) => file.path.contains('irnResponses_2026-10.enc'),
          ) &&
          shardFiles.any(
            (file) =>
                file.path.contains('ecommerceOperatorSupplies_2026-10.enc'),
          ),
      'Transactions were not separated into encrypted month shards.',
    );
    check(
      (await store.load())['sales'].length == 4 &&
          (await store.load())['gst2bRecords'].length == 1 &&
          (await store.load())['ecommerceOperatorSupplies'].single['id'] ==
              'table15-1' &&
          (await store.load())['ewayBills'].single['status'] ==
              'Draft · not issued' &&
          (await store.load())['irnResponses'].single['irn'] == 'a' * 64 &&
          (await store.load())['legacyVoucherHistory'].length == 1 &&
          (await store.load())['audit'].length == 620 &&
          (await store.load())['settings']['whatsapp']['accessToken'] ==
              'test-token-that-must-remain-encrypted' &&
          (await store.load())['sales'][0]['id'] == 'sale-2026' &&
          (await store.load())['sales'][1]['id'] == 'sale-2025' &&
          (await store.load())['sales'][2]['id'] == 'sale-2026-later' &&
          (await store.load())['business']['name'] == 'Test business',
      'Encrypted round-trip failed.',
    );

    final currentShards =
        await Directory('${folder.path}${Platform.pathSeparator}shards')
            .list(recursive: true)
            .where(
              (entity) =>
                  entity is File && entity.path.contains('sales_2025-12.enc'),
            )
            .cast<File>()
            .toList();
    check(currentShards.isNotEmpty, 'Expected monthly sales shard is missing.');
    await currentShards.first.writeAsString('tampered shard');
    check(
      (await store.load())['sales'].isEmpty,
      'A damaged shard was partially accepted instead of recovering a full snapshot.',
    );

    final updated = jsonDecode(jsonEncode(baseline)) as Map<String, dynamic>;
    updated['business']['name'] = 'Updated';
    await store.save(updated);
    await store.file.writeAsString('corrupt data');
    check(
      (await store.load())['business']['name'] == 'Test business',
      'Backup recovery failed.',
    );

    final selectedBackup = File(
      '${folder.path}${Platform.pathSeparator}selected.enc',
    );
    final sourceStore = BusinessStore(
      Directory('${folder.path}${Platform.pathSeparator}restore-source'),
      store.key,
    );
    await sourceStore.save({
      'business': {'name': 'Restored business'},
    });
    await sourceStore.exportBackup(selectedBackup);
    final restored = await store.restoreFromBackup(selectedBackup);
    check(
      restored['business']['name'] == 'Restored business' &&
          (await store.load())['business']['name'] == 'Restored business',
      'Verified backup restore did not replace data.',
    );

    final portableFolder = Directory(
      '${folder.path}${Platform.pathSeparator}portable',
    );
    final salt = randomBytes(16);
    final portable = BusinessStore(
      portableFolder,
      derivePasswordKey('strong test password', salt),
      salt: base64Encode(salt),
    );
    await portable.save(baseline);
    final reopened = await BusinessStore.openPortable(
      portableFolder,
      'strong test password',
    );
    check(
      (await reopened.load())['business']['name'] == 'Test business',
      'Portable password unlock failed.',
    );
    var wrongPasswordRejected = false;
    try {
      await BusinessStore.openPortable(portableFolder, 'incorrect password');
    } on FormatException {
      wrongPasswordRejected = true;
    }
    check(
      wrongPasswordRejected,
      'Portable workspace accepted an incorrect password.',
    );

    final portableRecoveryFolder = Directory(
      '${folder.path}${Platform.pathSeparator}portable-recovery',
    );
    final portableRecovery = BusinessStore(
      portableRecoveryFolder,
      derivePasswordKey('recovery test password', salt),
      salt: base64Encode(salt),
    );
    await portableRecovery.save({
      'business': {'name': 'Older portable snapshot'},
    });
    await portableRecovery.save({
      'business': {'name': 'Newer portable snapshot'},
    });
    await portableRecovery.save({
      'business': {'name': 'Latest portable snapshot'},
    });
    await portableRecovery.file.writeAsString('damaged current file');
    await portableRecovery.tempFile.writeAsString('damaged staged file');
    await portableRecovery.backupFile.writeAsString('damaged latest backup');
    final recoveredPortable = await BusinessStore.openPortable(
      portableRecoveryFolder,
      'recovery test password',
    );
    check(
      (await recoveredPortable.load())['business']['name'] ==
          'Older portable snapshot',
      'Portable unlock did not recover from an older retained snapshot.',
    );

    final unusedVolume =
        <String>[
          for (var code = 68; code <= 90; code++) String.fromCharCode(code),
        ].firstWhere(
          (letter) => !Directory('$letter:\\').existsSync(),
          orElse: () => '',
        );
    if (unusedVolume.isNotEmpty) {
      final rejectedPortableBackupPath =
          '$unusedVolume:\\AanganBackupGuardTest';
      final portableBackupGuard = BusinessStore(
        Directory(
          '${folder.path}${Platform.pathSeparator}portable-guard-workspace',
        ),
        enc.Key.fromSecureRandom(32),
        salt: base64Encode(randomBytes(16)),
      );
      await portableBackupGuard.save({
        'business': {'name': 'Portable backup guard'},
        'settings': {'automaticBackupPath': rejectedPortableBackupPath},
      });
      check(
        portableBackupGuard.automaticBackupError != null &&
            !Directory(rejectedPortableBackupPath).existsSync(),
        'Portable automatic backup wrote to a different host volume.',
      );
    }

    final automaticBackupFolder = Directory(
      '${folder.path}${Platform.pathSeparator}automatic-backups',
    );
    final automaticStore = BusinessStore(
      Directory('${folder.path}${Platform.pathSeparator}automatic-workspace'),
      enc.Key.fromSecureRandom(32),
    );
    for (var version = 0; version < 7; version++) {
      await automaticStore.save({
        'business': {'name': 'Automatic snapshot $version'},
        'settings': {'automaticBackupPath': automaticBackupFolder.path},
      });
      check(
        automaticStore.automaticBackupError == null,
        'An automatic encrypted backup failed to complete.',
      );
    }
    final automaticFiles =
        automaticBackupFolder
            .listSync()
            .whereType<File>()
            .where(
              (file) => file.uri.pathSegments.last.startsWith('business-auto-'),
            )
            .toList()
          ..sort(
            (a, b) =>
                b.uri.pathSegments.last.compareTo(a.uri.pathSegments.last),
          );
    check(
      automaticFiles.length == 5,
      'Automatic backup did not retain exactly the five newest versions.',
    );
    final automaticRestore = BusinessStore(
      Directory('${folder.path}${Platform.pathSeparator}automatic-restore'),
      automaticStore.key,
    );
    final restoredAutomaticData = await automaticRestore.restoreFromBackup(
      automaticFiles.first,
    );
    check(
      restoredAutomaticData['business']['name'] == 'Automatic snapshot 6' &&
          (await automaticRestore.load())['business']['name'] ==
              'Automatic snapshot 6',
      'The latest automatic backup could not be restored.',
    );

    final legacyFolder = Directory(
      '${folder.path}${Platform.pathSeparator}legacy',
    );
    await legacyFolder.create(recursive: true);
    const legacyPassword = 'legacy portable password';
    final legacyKey = enc.Key(
      Uint8List.fromList(
        sha256.convert(utf8.encode('aangan-portable:$legacyPassword')).bytes,
      ),
    );
    final legacyIv = enc.IV.fromSecureRandom(16);
    final legacyCipher = enc.Encrypter(
      enc.AES(legacyKey, mode: enc.AESMode.cbc),
    );
    final legacyCiphertext = legacyCipher.encrypt(
      jsonEncode(baseline),
      iv: legacyIv,
    );
    await File('${legacyFolder.path}${Platform.pathSeparator}business.enc')
        .writeAsString(
          jsonEncode({'iv': legacyIv.base64, 'data': legacyCiphertext.base64}),
        );
    final legacyStore = await BusinessStore.openPortable(
      legacyFolder,
      legacyPassword,
    );
    check(
      (await legacyStore.load())['business']['name'] == 'Test business',
      'Legacy portable file did not open.',
    );
    await legacyStore.save(baseline);
    final upgradedStore = await BusinessStore.openPortable(
      legacyFolder,
      legacyPassword,
    );
    check(
      (await upgradedStore.load())['business']['name'] == 'Test business',
      'Legacy portable upgrade failed.',
    );

    final tamperFolder = Directory(
      '${folder.path}${Platform.pathSeparator}tamper',
    );
    final tamperStore = BusinessStore(
      tamperFolder,
      enc.Key.fromSecureRandom(32),
    );
    await tamperStore.save(baseline);
    await tamperStore.file.writeAsString('not an encrypted payload');
    var corruptRejected = false;
    try {
      await tamperStore.load();
    } on FormatException {
      corruptRejected = true;
    }
    check(
      corruptRejected,
      'Corrupted data was accepted without a valid backup.',
    );
  } finally {
    await folder.delete(recursive: true);
  }
  stdout.writeln(
    'Verified login, role permissions, encrypted storage, recovery, and sale/purchase invariants.',
  );
}
