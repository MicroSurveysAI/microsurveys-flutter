import 'dart:io';

/// "ios", "android", or null on platforms the SDK doesn't support.
String? platformName() => Platform.isIOS ? 'ios' : (Platform.isAndroid ? 'android' : null);

/// The OS version as a plain number ("26.1"), or null when it can't be read.
///
/// iOS reports "Version 26.1 (Build 23B80)". Android reports the kernel, not the Android release,
/// so nothing is sent there.
String? osVersion() {
  if (!Platform.isIOS) return null;
  return RegExp(r'(\d+(?:\.\d+)*)').firstMatch(Platform.operatingSystemVersion)?.group(1);
}

/// The iOS major version, or null elsewhere.
int? iosMajorVersion() {
  final version = osVersion();
  return version == null ? null : int.tryParse(version.split('.').first);
}
