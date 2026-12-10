import 'package:material_ui/material_ui.dart';

const background = Color(0xff1d2021);
const sidebar = Color(0xff1b1b1a);
const detail = Color(0xff222221);
const panel = Color(0xff282725);
const border = Color(0xff3f3931);
const raised = Color(0xff332d27);
const ink = Color(0xfff2e5ca);
const muted = Color(0xffb3a68e);
const orange = Color(0xfffe9b60);
const green = Color(0xffb8bb6b);
const aqua = Color(0xff8ec49e);
const red = Color(0xfffb8274);

const engines = {
  'omnivoice': 'OmniVoice',
  'fish-s2-pro': 'Fish Audio S2 Pro',
  'spero-1': 'Spero-1',
  'voxcpm2': 'VoxCPM2',
  'cosyvoice3': 'CosyVoice 3',
  'qwen3-tts': 'Qwen3-TTS',
  'silero': 'Silero + OpenVoice V2',
  'mms-tts-rus': 'MMS-TTS · русский',
  'piper': 'Piper · русские голоса',
};

const presetVoiceEngines = {'mms-tts-rus', 'piper'};
const piperVoices = {
  'denis': 'Денис',
  'dmitri': 'Дмитрий',
  'irina': 'Ирина',
  'ruslan': 'Руслан',
};

bool supportsLoRA(String engine) =>
    engine != 'silero' && !presetVoiceEngines.contains(engine);

const devices = {
  '': 'По умолчанию',
  'cosy-auto': 'GPU → CPU',
  'hybrid': 'Гибридный',
  'cpu': 'CPU',
  'gpu': 'GPU',
};

ThemeData theme() {
  const scheme = ColorScheme.dark(
    primary: orange,
    onPrimary: Color(0xff251d18),
    secondary: aqua,
    surface: panel,
    onSurface: ink,
    error: red,
    outline: border,
  );
  final base = ThemeData(
    colorScheme: scheme,
    fontFamily: 'Nunito Sans',
    scaffoldBackgroundColor: background,
    dividerColor: border,
    splashFactory: InkRipple.splashFactory,
  );
  final text = base.textTheme.copyWith(
    headlineLarge: const TextStyle(
      fontFamily: 'Nunito',
      fontSize: 33,
      fontWeight: FontWeight.w900,
      color: ink,
    ),
    headlineSmall: const TextStyle(
      fontFamily: 'Nunito',
      fontSize: 23,
      fontWeight: FontWeight.w900,
      color: ink,
    ),
    titleMedium: const TextStyle(
      fontFamily: 'Nunito',
      fontSize: 16,
      fontWeight: FontWeight.w800,
      color: ink,
    ),
  );
  final outline = OutlineInputBorder(
    borderRadius: BorderRadius.circular(9),
    borderSide: const BorderSide(color: border),
  );
  final button = RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
  return base.copyWith(
    textTheme: text,
    dividerTheme: const DividerThemeData(color: border, thickness: 1),
    popupMenuTheme: PopupMenuThemeData(color: panel, shape: button),
    dialogTheme: DialogThemeData(
      backgroundColor: panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: button,
        minimumSize: const Size(0, 40),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        side: const BorderSide(color: border),
        shape: button,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: panel,
      hintStyle: const TextStyle(color: muted),
      border: outline,
      enabledBorder: outline,
      focusedBorder: outline.copyWith(
        borderSide: const BorderSide(color: orange),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      linearTrackColor: border,
      color: aqua,
    ),
  );
}

class StudioSelect extends StatelessWidget {
  const StudioSelect({
    required this.label,
    required this.value,
    required this.values,
    required this.changed,
    this.icon,
    this.expand = false,
    super.key,
  });
  final String label;
  final String value;
  final Map<String, String> values;
  final ValueChanged<String>? changed;
  final IconData? icon;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final current = values.containsKey(value) ? value : values.keys.firstOrNull;
    return Semantics(
      label: label,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: panel,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: border),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: muted),
                const SizedBox(width: 7),
              ],
              Flexible(
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: current,
                    onChanged: changed == null
                        ? null
                        : (next) {
                            if (next != null) changed!(next);
                          },
                    isExpanded: expand,
                    isDense: true,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    dropdownColor: panel,
                    borderRadius: BorderRadius.circular(9),
                    menuMaxHeight: 340,
                    icon: const Padding(
                      padding: EdgeInsets.only(left: 4),
                      child: Icon(
                        Icons.keyboard_arrow_down,
                        size: 17,
                        color: muted,
                      ),
                    ),
                    style: const TextStyle(
                      color: ink,
                      fontFamily: 'Nunito Sans',
                      fontSize: 13,
                    ),
                    selectedItemBuilder: (_) => values.values
                        .map(
                          (item) => Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              item,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    items: values.entries
                        .map(
                          (entry) => DropdownMenuItem(
                            value: entry.key,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.check,
                                  color: entry.key == current
                                      ? orange
                                      : Colors.transparent,
                                  size: 15,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    entry.value,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: entry.key == current
                                          ? orange
                                          : ink,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class Panel extends StatelessWidget {
  const Panel({
    required this.child,
    this.padding = const EdgeInsets.all(14),
    super.key,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => Material(
    color: panel,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(9),
      side: const BorderSide(color: border),
    ),
    child: Padding(padding: padding.add(const EdgeInsets.all(1)), child: child),
  );
}

class Tag extends StatelessWidget {
  const Tag(this.text, {this.color = muted, super.key});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: color.withValues(alpha: .25)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      child: Text(
        text,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 10,
          color: color,
        ),
      ),
    ),
  );
}

Widget mono(String text, {double size = 10, int? lines}) => Text(
  text,
  maxLines: lines,
  overflow: lines == null ? null : TextOverflow.ellipsis,
  style: TextStyle(fontFamily: 'JetBrains Mono', fontSize: size, color: muted),
);

void notice(BuildContext context, Object text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('$text'), backgroundColor: raised));
}
