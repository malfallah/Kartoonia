import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/library_mode.dart';
import '../state/app_state.dart';
import '../state/wcoflix_providers.dart';
import '../theme/theme.dart';
import '../widgets/screen_shell.dart';
import '../widgets/selectable_chip.dart';
import '../widgets/update_check_row.dart';

/// Settings: language, library, autoplay, and app updates. Nothing else.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(stringsProvider);
    final settings = ref.watch(settingsProvider);
    final sn = ref.read(settingsProvider.notifier);
    final mode = ref.watch(libraryModeProvider);
    final autoplay = settings.prefs['autoplay'] != 'off';

    Widget opt(String label, bool selected, VoidCallback onPressed,
            {bool autofocus = false}) =>
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 16),
          child: SelectableChip(
            label: label,
            selected: selected,
            autofocus: autofocus,
            padding: const EdgeInsets.symmetric(horizontal: 42, vertical: 18),
            radius: 16,
            fontSize: 25,
            minWidth: 150,
            onPressed: onPressed,
          ),
        );

    Widget group(String label, String? hint, List<Widget> options) => Padding(
          padding: const EdgeInsets.only(bottom: 44),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: AppColors.inkSoft)),
              if (hint != null) ...[
                const SizedBox(height: 6),
                Text(hint,
                    style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        color: AppColors.inkMute)),
              ],
              const SizedBox(height: 16),
              Row(children: options),
            ],
          ),
        );

    return ScreenShell(
      current: 'settings',
      background: AppColors.bg1,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Spacing.pad, 150, Spacing.pad, 80),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1180),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t['settings']!,
                  style: const TextStyle(
                      fontFamily: Fonts.display,
                      fontFamilyFallback: Fonts.fallback,
                      fontWeight: FontWeight.w600,
                      fontSize: 54,
                      color: AppColors.ink)),
              const SizedBox(height: 44),
              group(t['set_language']!, null, [
                opt('العربية', settings.lang == 'ar', () => sn.setLang('ar'),
                    autofocus: true),
                opt('English', settings.lang == 'en', () => sn.setLang('en')),
              ]),
              group(t['mode_title']!, t['mode_desc'], [
                for (final m in LibraryMode.values)
                  opt(
                    m == LibraryMode.arabic
                        ? t['mode_arabic']!
                        : t['mode_wcoflix']!,
                    mode == m,
                    () => ref.read(libraryModeProvider.notifier).set(m),
                  ),
              ]),
              group(t['set_autoplay']!, t['set_autoplay_hint'], [
                opt(t['on']!, autoplay, () => sn.setPref('autoplay', 'on')),
                opt(t['off']!, !autoplay, () => sn.setPref('autoplay', 'off')),
              ]),
              const UpdateCheckRow(),
            ],
          ),
        ),
      ),
    );
  }
}
