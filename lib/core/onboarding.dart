import 'gst_registrations.dart';

/// Validates the first-run business, owner, and storage details before a
/// workspace or any files are created.
String? validateOnboardingDetails({
  required String businessName,
  required String ownerName,
  required String ownerUsername,
  required String phone,
  required String gstin,
  required String gstState,
  required String pincode,
  required String currency,
  required String financialYearStart,
  required String ownerPassword,
  required String ownerPasswordConfirmation,
  required String storageMode,
  required String portablePath,
  required String portablePassword,
  required String portablePasswordConfirmation,
}) {
  if (businessName.trim().isEmpty) return 'Enter your business name.';
  if (ownerName.trim().isEmpty) return 'Enter the business owner name.';
  final username = ownerUsername.trim();
  if (username.length < 3 ||
      username.length > 40 ||
      !RegExp(r'^[A-Za-z0-9._@+-]+$').hasMatch(username)) {
    return 'Choose an owner login name (3–40 letters, numbers, or . _ @ + -).';
  }
  final cleanPhone = phone.trim();
  if (cleanPhone.isNotEmpty) {
    if (!RegExp(r'^[0-9+().\- ]+$').hasMatch(cleanPhone)) {
      return 'Enter a valid phone number or leave it blank.';
    }
    final digits = cleanPhone.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 7 || digits.length > 15) {
      return 'Phone number must contain 7 to 15 digits.';
    }
  }
  final cleanGstin = gstin.trim().toUpperCase();
  if (cleanGstin.isNotEmpty && !isValidGstin(cleanGstin)) {
    return 'Enter a valid 15-character GSTIN or leave it blank.';
  }
  final cleanState = gstState.trim();
  if (cleanState.isNotEmpty && !RegExp(r'^\d{2}$').hasMatch(cleanState)) {
    return 'GST state code must be two digits, such as 07.';
  }
  if (cleanGstin.isNotEmpty &&
      cleanState.isNotEmpty &&
      cleanGstin.substring(0, 2) != cleanState) {
    return 'GST state code must match the first two digits of the GSTIN.';
  }
  if (pincode.trim().isNotEmpty &&
      !RegExp(r'^\d{6}$').hasMatch(pincode.trim())) {
    return 'Enter a six-digit PIN code or leave it blank.';
  }
  if (currency.trim().isEmpty) return 'Choose a currency.';
  final yearStart = int.tryParse(financialYearStart.trim()) ?? 0;
  if (yearStart < 1 || yearStart > 12) {
    return 'Enter a financial year start month from 1 to 12.';
  }
  if (ownerPassword.length < 8) {
    return 'Choose an owner login password with at least 8 characters.';
  }
  if (ownerPassword != ownerPasswordConfirmation) {
    return 'The owner login passwords do not match.';
  }
  if (storageMode != 'Installed' && storageMode != 'Portable') {
    return 'Choose Installed or Portable storage.';
  }
  if (storageMode == 'Portable') {
    if (portablePath.trim().isEmpty) {
      return 'Choose a folder on your external drive.';
    }
    if (portablePassword.length < 8) {
      return 'Choose a portable data password with at least 8 characters.';
    }
    if (portablePassword != portablePasswordConfirmation) {
      return 'The portable data passwords do not match.';
    }
  }
  return null;
}

/// Creates and validates one reminder schedule using local wall-clock time.
Map<String, dynamic> buildOnboardingReminderSchedule({
  required String mode,
  required String dayText,
  required String time,
  required String dateTimeText,
  DateTime? now,
}) {
  final day = int.tryParse(dayText.trim()) ?? 0;
  if (mode == 'Weekly') {
    if (day < 1 ||
        day > 7 ||
        !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(time.trim())) {
      throw const FormatException(
        'Choose a weekday from 1 to 7 and a valid time such as 09:30.',
      );
    }
    return {'mode': mode, 'day': day, 'time': time.trim(), 'at': ''};
  }
  if (mode == 'One-time') {
    final scheduledAt = DateTime.tryParse(
      dateTimeText.trim().replaceFirst(' ', 'T'),
    );
    if (scheduledAt == null || !scheduledAt.isAfter(now ?? DateTime.now())) {
      throw const FormatException(
        'Enter a future local date and time, such as 2026-11-01 09:30.',
      );
    }
    return {
      'mode': mode,
      'day': day < 1 || day > 7 ? 1 : day,
      'time': time.trim(),
      'at': scheduledAt.toIso8601String(),
    };
  }
  if (mode == 'Disabled') {
    return {
      'mode': mode,
      'day': day < 1 || day > 7 ? 1 : day,
      'time': time.trim(),
      'at': '',
    };
  }
  throw const FormatException('Choose Disabled, Weekly, or One-time.');
}

/// Validates optional Meta Cloud API credentials. All fields may stay empty
/// so the owner can finish account setup later in Settings.
String? validateWhatsAppSetup({
  required bool enabled,
  required String apiVersion,
  required String phoneNumberId,
  required String accessToken,
  required String language,
  required String dueTemplate,
  required String overdueTemplate,
  required String reorderTemplate,
}) {
  if (!enabled) return null;
  final version = apiVersion.trim();
  final phoneId = phoneNumberId.trim();
  final token = accessToken.trim();
  if (version.isNotEmpty && !RegExp(r'^v\d+\.\d+$').hasMatch(version)) {
    return 'Enter a Meta Graph API version such as v26.0.';
  }
  if (phoneId.isNotEmpty && !RegExp(r'^\d{5,30}$').hasMatch(phoneId)) {
    return 'Enter the WhatsApp phone number ID from Meta.';
  }
  if (phoneId.isEmpty != token.isEmpty) {
    return 'Enter both the WhatsApp phone number ID and access token, or leave both empty to configure later.';
  }
  if (token.isNotEmpty && token.length < 20) {
    return 'The WhatsApp access token looks incomplete.';
  }
  if (language.trim().isNotEmpty &&
      !RegExp(r'^[A-Za-z]{2,3}([_-][A-Za-z0-9]+)*$')
          .hasMatch(language.trim())) {
    return 'Enter a valid approved template language, such as en or en_US.';
  }
  for (final template in [dueTemplate, overdueTemplate, reorderTemplate]) {
    if (template.trim().isNotEmpty &&
        !RegExp(r'^[a-z0-9_]{2,512}$').hasMatch(template.trim())) {
      return 'Template names may contain lowercase letters, numbers, and underscores.';
    }
  }
  return null;
}
