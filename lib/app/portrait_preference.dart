import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Native portrait preference only. Adaptive layouts remain necessary when
/// a platform/windowing mode cannot honor the request.
Future<void> initializeFlutter() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await SystemChrome.setPreferredOrientations(
      const [DeviceOrientation.portraitUp],
    );
  } on PlatformException {
    // Continue with constraint-driven layout.
  } on MissingPluginException {
    // Continue when the development platform lacks orientation control.
  }
}
