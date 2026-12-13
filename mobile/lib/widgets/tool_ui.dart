import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_colors.dart';

/// Общие переиспользуемые куски интерфейса инструментов (см.
/// frontend-v2/public/tools/*/index.html) — шапка, теговый пилл, интро-бокс,
/// поле времени ЧЧ:ММ:СС, FAQ-аккордеон, CTA-блок. Каждый инструмент-экран
/// собирается из этих же частей, чтобы не плодить копии одной и той же вёрстки.

AppBar toolAppBar(
  BuildContext context,
  AppColors c,
  VoidCallback onToggleTheme,
) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return AppBar(
    backgroundColor: c.surface,
    elevation: 0,
    foregroundColor: c.text,
    // automaticallyImplyLeading оставлен по умолчанию (true) — Flutter сам
    // показывает "назад" только когда экран реально запушен поверх другого
    // (Navigator.canPop), и прячет её на самом верхнем/домашнем экране.
    title: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Image.asset('assets/images/logo.png', width: 28, height: 28),
        ),
        const SizedBox(width: 8),
        RichText(
          text: TextSpan(
            style: TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontFamilyFallback: const ['NotoSans'],
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: c.text,
            ),
            children: [
              TextSpan(
                text: 'AI',
                style: TextStyle(color: c.brand),
              ),
              const TextSpan(text: 'RunningCoach'),
            ],
          ),
        ),
      ],
    ),
    actions: [
      IconButton(
        icon: Icon(
          isDark ? Icons.wb_sunny_outlined : Icons.dark_mode_outlined,
          color: c.text2,
        ),
        onPressed: onToggleTheme,
        tooltip: 'Сменить тему',
      ),
    ],
  );
}

Widget toolTag(AppColors c, IconData icon, String label) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
  decoration: BoxDecoration(
    color: c.brandLight,
    borderRadius: BorderRadius.circular(20),
    border: Border.all(color: c.brand.withValues(alpha: 0.2)),
  ),
  child: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 12, color: c.brand),
      const SizedBox(width: 6),
      Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: c.brand,
        ),
      ),
    ],
  ),
);

// BoxDecoration не разрешает разноцветные стороны border вместе с borderRadius
// (ассерт "borderRadius can only be given on borders with uniform colors") —
// вместо border-left другого цвета рисуем акцентную полосу отдельным
// Container'ом внутри Row, а внешний border делаем однотонным.
Widget toolIntroBox(AppColors c, String text) => ClipRRect(
  borderRadius: const BorderRadius.only(
    topRight: Radius.circular(AppRadius.rMd),
    bottomRight: Radius.circular(AppRadius.rMd),
  ),
  child: Container(
    decoration: BoxDecoration(
      color: c.surface,
      border: Border.all(color: c.border),
    ),
    child: IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(width: 3, color: c.brand),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
              child: Text(
                text,
                style: TextStyle(fontSize: 15, color: c.text2, height: 1.5),
              ),
            ),
          ),
        ],
      ),
    ),
  ),
);

InputDecoration toolFieldDecoration(AppColors c) => InputDecoration(
  filled: true,
  fillColor: c.surface2,
  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(AppRadius.r),
    borderSide: BorderSide(color: c.border2),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(AppRadius.r),
    borderSide: BorderSide(color: c.border2),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(AppRadius.r),
    borderSide: BorderSide(color: c.brand, width: 2),
  ),
);

Widget toolFieldLabel(AppColors c, String text) => Padding(
  padding: const EdgeInsets.only(bottom: 8),
  child: Text(
    text,
    style: TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.6,
      color: c.text3,
    ),
  ),
);

Widget toolTimeField(AppColors c, TextEditingController ctrl) => TextField(
  controller: ctrl,
  keyboardType: TextInputType.number,
  textAlign: TextAlign.center,
  maxLength: 2,
  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: c.text),
  decoration: const InputDecoration(
    border: InputBorder.none,
    hintText: '00',
    counterText: '',
    isDense: true,
  ),
);

/// Поле "часы : минуты : секунды" — та же .time-input вёрстка на всех
/// инструментах, где нужно ввести время. labels — на случай других единиц
/// (нормативы бега переключают на "минуты/секунды/сотые" для коротких дистанций).
Widget toolTimeInputRow(
  AppColors c, {
  required TextEditingController hCtrl,
  required TextEditingController mCtrl,
  required TextEditingController sCtrl,
  List<String> labels = const ['часы', 'минуты', 'секунды'],
}) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Container(
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border.all(color: c.border2),
        borderRadius: BorderRadius.circular(AppRadius.r),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          Expanded(child: toolTimeField(c, hCtrl)),
          Text(
            ':',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: c.text3,
            ),
          ),
          Expanded(child: toolTimeField(c, mCtrl)),
          Text(
            ':',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: c.text3,
            ),
          ),
          Expanded(child: toolTimeField(c, sCtrl)),
        ],
      ),
    ),
    const SizedBox(height: 4),
    Row(
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0) const SizedBox(width: 16),
          Expanded(
            child: Center(
              child: Text(
                labels[i],
                style: TextStyle(fontSize: 10, color: c.text3),
              ),
            ),
          ),
        ],
      ],
    ),
  ],
);

Widget toolCalcButton(AppColors c, String label, VoidCallback onPressed) =>
    SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: c.brand,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.rMd),
          ),
          elevation: 0,
        ),
        child: Text(
          label,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
    );

/// Аккордеон FAQ. Material вокруг ExpansionTile — иначе ListTile ink-эффекты
/// красятся под фоном внешнего Container'а и Flutter кидает assertion
/// "ListTile background color or ink splashes may be invisible".
List<Widget> toolFaqItems(
  BuildContext context,
  AppColors c,
  List<(String, String)> items,
) => items
    .map(
      (f) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          border: Border.all(color: c.border),
          borderRadius: BorderRadius.circular(AppRadius.rMd),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: c.surface,
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: const EdgeInsets.symmetric(horizontal: 18),
              childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
              title: Text(
                f.$1,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: c.text,
                ),
              ),
              iconColor: c.brand,
              collapsedIconColor: c.brand,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    f.$2,
                    style: TextStyle(color: c.text2, fontSize: 13, height: 1.5),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    )
    .toList();

Future<void> openRegister(
  String utmCampaign, {
  String utmMedium = 'cta',
}) async {
  final uri = Uri.parse(
    'https://airunningcoach.pro/?register=1&utm_source=mobile_app&utm_medium=$utmMedium&utm_campaign=$utmCampaign',
  );
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

Widget toolCtaBlock(
  AppColors c, {
  required String title,
  required String body,
  required String buttonText,
  required String utmCampaign,
}) => Container(
  width: double.infinity,
  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
  decoration: BoxDecoration(
    gradient: LinearGradient(
      colors: [c.brand, const Color(0xFFFF6B35)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
    borderRadius: BorderRadius.circular(AppRadius.rXl),
  ),
  child: Column(
    children: [
      Text(
        title,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: 'PlusJakartaSans',
          fontFamilyFallback: const ['NotoSans'],
          fontSize: 21,
          fontWeight: FontWeight.w800,
          color: Colors.white,
          letterSpacing: -0.3,
        ),
      ),
      const SizedBox(height: 10),
      Text(
        body,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.88),
          fontSize: 14,
          height: 1.5,
        ),
      ),
      const SizedBox(height: 22),
      ElevatedButton(
        onPressed: () => openRegister(utmCampaign),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: c.brand,
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.rMd),
          ),
          elevation: 0,
        ),
        child: Text(
          buttonText,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
      ),
      const SizedBox(height: 10),
      Text(
        'Бесплатно + 48 ч Premium в подарок · Без привязки карты',
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.7),
          fontSize: 11,
        ),
      ),
    ],
  ),
);

const toolDistanceOptions = [
  ('5', '5 км'),
  ('10', '10 км'),
  ('21.0975', 'Полумарафон (21,1 км)'),
  ('42.195', 'Марафон (42,2 км)'),
  ('custom', 'Своя дистанция'),
];
