import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'studio.dart';
import 'theme.dart';

enum _ScaleAction {
  decrease('Уменьшить', Icons.remove),
  increase('Увеличить', Icons.add),
  reset('Вернуть 100%', Icons.restart_alt);

  const _ScaleAction(this.label, this.icon);
  final String label;
  final IconData icon;

  int value(int current) => switch (this) {
    decrease => current - Studio.scaleStep,
    increase => current + Studio.scaleStep,
    reset => Studio.defaultScale,
  };

  bool available(int current) => switch (this) {
    decrease => current > Studio.minScale,
    increase => current < Studio.maxScale,
    reset => current != Studio.defaultScale,
  };
}

Future<void> _adjust(
  BuildContext context,
  Studio studio,
  _ScaleAction action,
) async {
  try {
    await studio.setInterfaceScale(action.value(studio.interfaceScale));
  } catch (error) {
    if (context.mounted) {
      notice(context, 'Не удалось сохранить масштаб: $error');
    }
  }
}

class InterfaceScaleMenu extends StatelessWidget {
  const InterfaceScaleMenu(this.studio, {super.key});
  final Studio studio;

  @override
  Widget build(BuildContext context) => PopupMenuButton<_ScaleAction>(
    tooltip: 'Масштаб интерфейса · ${studio.interfaceScale}%',
    enabled: studio.initialized,
    icon: const Icon(Icons.zoom_in, size: 20),
    onSelected: (action) => _adjust(context, studio, action),
    itemBuilder: (context) => [
      PopupMenuItem(
        enabled: false,
        child: Text('Масштаб интерфейса · ${studio.interfaceScale}%'),
      ),
      for (final action in _ScaleAction.values)
        PopupMenuItem(
          value: action,
          enabled: action.available(studio.interfaceScale),
          child: Row(
            children: [
              Icon(action.icon, size: 17),
              const SizedBox(width: 8),
              Text(action.label),
            ],
          ),
        ),
    ],
  );
}

class InterfaceScale extends StatelessWidget {
  const InterfaceScale({required this.studio, required this.child, super.key});
  final Studio studio;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mac = Theme.of(context).platform == TargetPlatform.macOS;
    SingleActivator shortcut(LogicalKeyboardKey key, {bool shift = false}) =>
        SingleActivator(key, control: !mac, meta: mac, shift: shift);

    return CallbackShortcuts(
      bindings: {
        shortcut(LogicalKeyboardKey.equal): () =>
            _adjust(context, studio, _ScaleAction.increase),
        shortcut(LogicalKeyboardKey.equal, shift: true): () =>
            _adjust(context, studio, _ScaleAction.increase),
        shortcut(LogicalKeyboardKey.add): () =>
            _adjust(context, studio, _ScaleAction.increase),
        shortcut(LogicalKeyboardKey.add, shift: true): () =>
            _adjust(context, studio, _ScaleAction.increase),
        shortcut(LogicalKeyboardKey.numpadAdd): () =>
            _adjust(context, studio, _ScaleAction.increase),
        shortcut(LogicalKeyboardKey.minus): () =>
            _adjust(context, studio, _ScaleAction.decrease),
        shortcut(LogicalKeyboardKey.numpadSubtract): () =>
            _adjust(context, studio, _ScaleAction.decrease),
        shortcut(LogicalKeyboardKey.digit0): () =>
            _adjust(context, studio, _ScaleAction.reset),
        shortcut(LogicalKeyboardKey.numpad0): () =>
            _adjust(context, studio, _ScaleAction.reset),
      },
      child: ListenableBuilder(
        listenable: studio,
        child: child,
        builder: (context, child) {
          final factor = studio.interfaceScale / 100;
          final media = MediaQuery.of(context);
          return LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest / factor;
              return ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: size.width,
                  maxWidth: size.width,
                  minHeight: size.height,
                  maxHeight: size.height,
                  child: Transform.scale(
                    alignment: Alignment.topLeft,
                    scale: factor,
                    child: MediaQuery(
                      data: media.copyWith(
                        size: size,
                        devicePixelRatio: media.devicePixelRatio * factor,
                        padding: media.padding / factor,
                        viewPadding: media.viewPadding / factor,
                        viewInsets: media.viewInsets / factor,
                        systemGestureInsets: media.systemGestureInsets / factor,
                      ),
                      child: child!,
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
