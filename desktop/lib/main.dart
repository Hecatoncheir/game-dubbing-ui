import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:material_ui/material_ui.dart';

import 'src/home.dart';
import 'src/interface_scale.dart';
import 'src/studio.dart';
import 'src/theme.dart';

void main(List<String> arguments) {
  WidgetsFlutterBinding.ensureInitialized();
  final studio = Studio(arguments);
  runApp(StudioApp(studio: studio));
  unawaited(studio.start());
}

class StudioApp extends StatefulWidget {
  const StudioApp({required this.studio, super.key});
  final Studio studio;
  @override
  State<StudioApp> createState() => _StudioAppState();
}

class _StudioAppState extends State<StudioApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onExitRequested: () async {
        await widget.studio.shutdown();
        return AppExitResponse.exit;
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Студия озвучки',
    debugShowCheckedModeBanner: false,
    theme: theme(),
    locale: const Locale('ru'),
    supportedLocales: const [Locale('ru')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (context, child) =>
        InterfaceScale(studio: widget.studio, child: child!),
    home: Home(studio: widget.studio),
  );
}
