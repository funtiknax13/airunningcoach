import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppSettings extends ChangeNotifier {
  ThemeMode mode = ThemeMode.light;
  String language = 'ru';
  final Map<String, Map<String, dynamic>> _translations = {};
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    mode = prefs.getBool('dark_theme') == true
        ? ThemeMode.dark
        : ThemeMode.light;
    language = prefs.getString('language') ?? 'ru';
    for (final lang in ['ru', 'en']) {
      _translations[lang] = jsonDecode(
        await rootBundle.loadString('assets/i18n/$lang.json'),
      ) as Map<String, dynamic>;
    }
    notifyListeners();
  }

  String t(String key, [Map<String, Object> parameters = const {}]) {
    dynamic value = _translations[language];
    for (final part in key.split('.')) {
      value = value is Map ? value[part] : null;
    }
    var text = value is String ? value : key;
    parameters.forEach((key, value) {
      text = text.replaceAll('{$key}', value.toString());
    });
    return text;
  }

  Future<void> toggleTheme() async {
    mode = mode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    notifyListeners();
    (await SharedPreferences.getInstance()).setBool(
      'dark_theme',
      mode == ThemeMode.dark,
    );
  }

  Future<void> toggleLanguage() async {
    language = language == 'ru' ? 'en' : 'ru';
    notifyListeners();
    (await SharedPreferences.getInstance()).setString('language', language);
  }
}
