import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'services/chime_platform_service.dart';
import 'state/chime_controller.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CheckTimerApp());
}

class CheckTimerApp extends StatefulWidget {
  const CheckTimerApp({
    super.key,
    this.controller,
  });

  final ChimeController? controller;

  @override
  State<CheckTimerApp> createState() => _CheckTimerAppState();
}

class _CheckTimerAppState extends State<CheckTimerApp> with WidgetsBindingObserver {
  late final ChimeController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsController = widget.controller == null;
    _controller = widget.controller ??
        ChimeController(
          gateway: MethodChannelChimePlatformGateway(),
          isAndroid: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
        );
    _controller.initialize();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _controller.syncState();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CheckTimer',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      home: HomeScreen(controller: _controller),
    );
  }
}
