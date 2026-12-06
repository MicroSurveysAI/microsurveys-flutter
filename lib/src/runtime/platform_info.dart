// Facts about the device the SDK reports and adapts to. `dart:io` where available; nothing on
// other Flutter targets (the SDK supports iOS and Android only).

export 'platform_info_stub.dart' if (dart.library.io) 'platform_info_io.dart';
