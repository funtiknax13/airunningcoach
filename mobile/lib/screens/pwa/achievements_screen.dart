import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../state/coach_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/pwa_ui.dart';
import 'profile_screen.dart';
import 'activities_screen.dart';

class AchievementsScreen extends StatefulWidget {
  const AchievementsScreen({super.key, this.embedded = false});
  final bool embedded;
  @override
  State<AchievementsScreen> createState() => _AchievementsScreenState();
}

class _AchievementsScreenState extends State<AchievementsScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) context.read<CoachStore>().loadAchievements();
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<CoachStore>(), c = colorsOf(context);
    final records = objects(store.achievements['personal_records']),
        badges = objects(store.achievements['badges']);
    final body = PageBody(
      refresh: store.loadAchievements,
      children: [
        LoadNotice('achievements', retry: store.loadAchievements),
        if (store.achievements['gender_required'] == true)
          PwaCard(
            child: Column(
              children: [
                Text(tr(context, 'achievements.genderRequired')),
                TextButton(
                  onPressed: () => openPage(context, const ProfileScreen()),
                  child: Text(tr(context, 'achievements.genderRequiredCta')),
                ),
              ],
            ),
          ),
        Text(
          tr(context, 'achievements.recordsTitle'),
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
        ),
        const SizedBox(height: 6),
        Text(
          tr(context, 'achievements.subtitle'),
          style: TextStyle(fontSize: 12, color: c.text2),
        ),
        const SizedBox(height: 16),
        for (final record in records)
          PwaCard(
            title: record['distance_label']?.toString() ?? '',
            icon: Icons.flag_outlined,
            trailing: record['matched'] == true
                ? IconButton(
                    icon: const Icon(Icons.share_outlined, size: 18),
                    onPressed: () => SharePlus.instance.share(
                      ShareParams(
                        text:
                            '${record['distance_label']}: ${duration(number(record['time_sec']) / 60)} · AIRunningCoach',
                      ),
                    ),
                  )
                : null,
            child: record['matched'] != true
                ? Text(
                    tr(context, 'achievements.noRecord'),
                    style: TextStyle(color: c.text3),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        record['distance_key'] == 'longest'
                            ? '${number(record['distance_km']).toStringAsFixed(2)} км'
                            : duration(number(record['time_sec']) / 60),
                        style: const TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${pace(record['pace_min_km'])} /км',
                        style: TextStyle(color: c.text2),
                      ),
                      if (record['achieved_rank_label'] != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            '🏅 ${record['achieved_rank_label']}',
                            style: TextStyle(
                              color: c.brand,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      if (record['next_rank_label'] != null)
                        Text(
                          'До «${record['next_rank_label']}»: ${duration(number(record['gap_sec']) / 60)}',
                          style: TextStyle(fontSize: 12, color: c.text2),
                        ),
                      if (record['activity_id'] != null)
                        TextButton(
                          onPressed: () => openPage(
                            context,
                            ActivityDetailScreen(
                              id: number(record['activity_id']).toInt(),
                            ),
                          ),
                          child: Text(tr(context, 'achievements.viewActivity')),
                        ),
                    ],
                  ),
          ),
        Text(
          tr(context, 'achievements.badgesTitle'),
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, box) => Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final badge in badges)
                SizedBox(
                  width: (box.maxWidth - 10) / 2,
                  child: PwaCard(
                    child: Opacity(
                      opacity: badge['unlocked'] == true ? 1 : .4,
                      child: Column(
                        children: [
                          Image.asset(
                            'assets/images/badges/${badge['key']}.png',
                            width: 76,
                            height: 76,
                            errorBuilder: (_, _, _) => Icon(
                              Icons.workspace_premium_outlined,
                              color: c.brand,
                              size: 42,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            badge['label']?.toString() ?? '',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            badge['description']?.toString() ?? '',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 10, color: c.text2),
                          ),
                          if (badge['earned_at'] != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                fmtDate(context, badge['earned_at']),
                                style: TextStyle(fontSize: 9, color: c.text3),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    return widget.embedded
        ? body
        : StandalonePage(title: tr(context, 'nav.achievements'), body: body);
  }
}
