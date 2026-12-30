import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'pages/main_menu_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
    DeviceOrientation.landscapeRight,
    DeviceOrientation.landscapeLeft,
  ]);
  runApp(SnookerScoreboardApp());
}

enum _AppPalette {
  felt('Felt green', Color(0xFF82B96C), Brightness.dark),
  blue('Midnight blue', Color(0xFF84A9E8), Brightness.dark),
  ivory('Ivory', Color(0xFF497151), Brightness.light);

  const _AppPalette(this.label, this.seed, this.brightness);
  final String label;
  final Color seed;
  final Brightness brightness;
}

class SnookerScoreboardApp extends StatefulWidget {
  @override
  State<SnookerScoreboardApp> createState() => _SnookerScoreboardAppState();
}

class _SnookerScoreboardAppState extends State<SnookerScoreboardApp> {
  static const _paletteKey = 'app_palette';
  _AppPalette _palette = _AppPalette.felt;
  bool _userSelectedPalette = false;

  @override
  void initState() {
    super.initState();
    _restorePalette();
  }

  Future<void> _restorePalette() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || _userSelectedPalette) return;
    final saved = prefs.getString(_paletteKey);
    setState(() {
      _palette = _AppPalette.values.firstWhere(
        (palette) => palette.name == saved,
        orElse: () => _AppPalette.felt,
      );
    });
  }

  Future<void> _selectPalette(_AppPalette palette) async {
    setState(() {
      _userSelectedPalette = true;
      _palette = palette;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_paletteKey, palette.name);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.fromSeed(
      seedColor: _palette.seed,
      brightness: _palette.brightness,
    );
    return MaterialApp(
      title: 'Snooker Scoreboard',
      theme: ThemeData(
        colorScheme: colors,
        appBarTheme: AppBarTheme(
          systemOverlayStyle: _palette.brightness == Brightness.dark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
        ),
        dataTableTheme: DataTableThemeData(
          headingRowColor: WidgetStatePropertyAll(colors.surfaceContainerHigh),
        ),
      ),
      home: MainMenuPage(
        themePicker: PopupMenuButton<_AppPalette>(
          tooltip: 'App theme',
          icon: const Icon(Icons.palette_outlined),
          initialValue: _palette,
          onSelected: _selectPalette,
          itemBuilder: (context) => [
            for (final palette in _AppPalette.values)
              CheckedPopupMenuItem(
                value: palette,
                checked: palette == _palette,
                child: Text(palette.label),
              ),
          ],
        ),
      ),
    );
  }
}
