import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/main.dart' as app;

Widget authPage(String kind, Future<void> Function() request) {
  if (kind == 'owner') {
    return app.FirstUserPage(onCreate: (username, password) => request());
  }
  if (kind == 'unlock') {
    return app.UnlockPage(
      path: 'synthetic-workspace',
      error: '',
      onUnlock: (password) => request(),
      onReset: () async {},
    );
  }
  return app.LoginPage(
    users: const [],
    onLogin: (username, password) => request(),
    onReset: () async {},
  );
}

Future<void> enterCredentials(WidgetTester tester, String kind) async {
  final fields = find.byType(TextField);
  if (kind != 'unlock') await tester.enterText(fields.first, 'owner');
  await tester.enterText(fields.last, 'synthetic-pass');
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump();
}

void main() {
  for (final kind in ['login', 'unlock', 'owner']) {
    testWidgets(
      '$kind permits one pending keyboard submission and retains failed input',
      (tester) async {
        final pending = Completer<void>();
        var attempts = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: authPage(kind, () {
              attempts++;
              return pending.future;
            }),
          ),
        );
        await enterCredentials(tester, kind);
        await tester.tap(find.byType(TextField).last);
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        try {
          expect(attempts, 1);
          expect(
            tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
            isNull,
          );
        } finally {
          pending.completeError(StateError('synthetic failure'));
          await tester.pumpAndSettle();
        }
        final field = tester.widget<TextField>(find.byType(TextField).last);
        expect(field.obscureText, isTrue);
        expect(field.controller!.text, 'synthetic-pass');
        expect(
          tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNotNull,
        );
        expect(
          find.textContaining(
            kind == 'login'
                ? 'incorrect'
                : kind == 'unlock'
                ? 'Could not unlock'
                : 'Could not save',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('$kind handles a failed request after leaving the screen', (
      tester,
    ) async {
      final pending = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(home: authPage(kind, () => pending.future)),
      );
      await enterCredentials(tester, kind);
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      pending.completeError(StateError('synthetic failure'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'missing installed key offers portable recovery without deletion',
    (tester) async {
      var opened = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: app.InstalledKeyRecoveryPage(
            error: 'Synthetic unavailable key',
            onOpenPortable: () => opened++,
          ),
        ),
      );
      expect(find.text('Workspace key unavailable'), findsOneWidget);
      expect(find.textContaining('Delete workspace'), findsNothing);
      await tester.tap(find.text('Open a portable workspace copy'));
      await tester.pump();
      expect(opened, 1);
    },
  );
}
