import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../l10n/nutriscan_strings.dart';
import '../../state/fit_state.dart';
import '../../state/nutriscan_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui_kit.dart';

class NutriEngagementScreen extends StatefulWidget {
  const NutriEngagementScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  State<NutriEngagementScreen> createState() => _NutriEngagementScreenState();
}

class _NutriEngagementScreenState extends State<NutriEngagementScreen> {
  late int _tab = widget.initialTab;

  @override
  void initState() {
    super.initState();
    nutri.addListener(_onUpdate);
    fit.addListener(_onUpdate);
  }

  @override
  void dispose() {
    nutri.removeListener(_onUpdate);
    fit.removeListener(_onUpdate);
    super.dispose();
  }

  void _onUpdate() {
    if (mounted) setState(() {});
  }

  Future<void> _addFamilyDialog() async {
    final nameCtrl = TextEditingController();
    final relCtrl = TextEditingController(text: 'Family Member');
    final calCtrl = TextEditingController(text: '1850');
    String diet = 'vegetarian';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AppSheet(
        children: [
          Text(NsCopy.addFamilyTitle,
              style: AppTheme.f(19, weight: FontWeight.w800, color: context.gc.text)),
          const SizedBox(height: 12),
          TextField(
            controller: nameCtrl,
            decoration: InputDecoration(labelText: 'Name', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: relCtrl,
            decoration: InputDecoration(labelText: 'Relation', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: calCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: 'Daily Calorie Target', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: diet,
            decoration: InputDecoration(labelText: 'Dietary Preference', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
            items: const [
              const DropdownMenuItem(value: 'vegetarian', child: Text(NsCopy.vegetarian)),
              const DropdownMenuItem(value: 'vegan', child: Text(NsCopy.vegan)),
              const DropdownMenuItem(value: 'non_veg', child: Text(NsCopy.nonVeg)),
            ],
            onChanged: (v) => diet = v ?? 'vegetarian',
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 46,
            child: FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                await nutri.addDemoFamilyMember(
                  name: nameCtrl.text,
                  relation: relCtrl.text,
                  dietaryPreference: diet,
                  calorieTarget: int.tryParse(calCtrl.text) ?? 1900,
                );
                if (mounted) Navigator.of(context).pop();
              },
              child: const Text(NsCopy.addProtoMemberBtn),
            ),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    relCtrl.dispose();
    calCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final today = DateTime.now();
    final mealsToday = fit.entriesOn(today).length;
    final waterToday = fit.sipsOn(today);
    final workouts = fit.sessions.length;
    final points = nutri.demoNutriPoints;
    final streak = nutri.demoHabitStreakDays;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 120),
        children: [
          ScreenHeader(
            title: _tab == 0 ? 'NutriPoints (Demo)' : 'Family & Premium (Demo)',
            onBack: fit.popRoute,
          ),
          const SizedBox(height: 10),
          SoftCard(
            color: gc.warn.withValues(alpha: 0.12),
            borderColor: gc.warn.withValues(alpha: 0.45),
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(PhosphorIconsFill.info, color: gc.warn, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    NsCopy.demoDisclaimer,
                    style: AppTheme.f(11.5, weight: FontWeight.w600, color: gc.text),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  label: const Center(child: Text(NsCopy.nutriPointsTab)),
                  selected: _tab == 0,
                  onSelected: (_) => setState(() => _tab = 0),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ChoiceChip(
                  label: const Center(child: Text(NsCopy.familyPremiumTab)),
                  selected: _tab == 1,
                  onSelected: (_) => setState(() => _tab = 1),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_tab == 0) ...[
            SoftCard(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(NsCopy.nutriPointsKicker, style: kickerStyle(gc)),
                        const SizedBox(height: 4),
                        Text('$points pts', style: AppTheme.d(32, weight: FontWeight.w800, color: gc.accent)),
                        const SizedBox(height: 4),
                        Text('$streak day healthy habit streak',
                            style: AppTheme.f(13, weight: FontWeight.w600, color: gc.textSecondary)),
                      ],
                    ),
                  ),
                  Icon(PhosphorIconsFill.trophy, size: 42, color: gc.brass),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(NsCopy.challengesKicker, style: kickerStyle(gc)),
            const SizedBox(height: 8),
            _challengeCard(gc, 'Meal Logging Champion', 'Log 3 meals today ($mealsToday/3)', mealsToday / 3, '+75 demo pts'),
            _challengeCard(gc, 'Hydration Streak', 'Reach 2000 ml water today ($waterToday/2000 ml)', waterToday / 2000, '+40 demo pts'),
            _challengeCard(gc, 'Smart Chef', 'Save generated AI recipes (${nutri.savedRecipes.length}/2)', nutri.savedRecipes.length / 2, '+40 demo pts'),
            _challengeCard(gc, 'Hybrid Athlete', 'Log workouts ($workouts/3)', workouts / 3, '+90 demo pts'),
          ] else ...[
            SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(PhosphorIconsFill.crown, color: gc.brass, size: 22),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(NsCopy.plusPreviewTitle,
                            style: AppTheme.f(17, weight: FontWeight.w800, color: gc.text)),
                      ),
                      Switch(
                        value: nutri.demoPremiumPreview,
                        onChanged: nutri.toggleDemoPremium,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    NsCopy.plusPreviewDesc,
                    style: AppTheme.f(12.5, color: gc.textSecondary, height: 1.4),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(NsCopy.familyKicker, style: kickerStyle(gc)),
                TextButton.icon(
                  onPressed: _addFamilyDialog,
                  icon: const Icon(PhosphorIconsBold.plus, size: 15),
                  label: const Text(NsCopy.addMemberBtn),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final m in nutri.familyMembers) ...[
              SoftCard(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: gc.accentSoft,
                      child: Icon(PhosphorIconsFill.user, color: gc.accent, size: 18),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${m.name} (${m.relation})',
                              style: AppTheme.f(14.5, weight: FontWeight.w700, color: gc.text)),
                          Text(
                            '${m.dietaryPreference} • ${m.dailyCalorieTarget} kcal/day',
                            style: AppTheme.f(12, color: gc.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    if (m.id != 'fam_1')
                      IconButton(
                        onPressed: () => nutri.removeDemoFamilyMember(m.id),
                        icon: Icon(PhosphorIconsRegular.trash, size: 18, color: gc.textTertiary),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ],
      ),
    );
  }

  Widget _challengeCard(GymColors gc, String title, String sub, double pct, String badge) {
    final p = pct.clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SoftCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(child: Text(title, style: AppTheme.f(14.5, weight: FontWeight.w700, color: gc.text))),
                Text(badge, style: AppTheme.f(11.5, weight: FontWeight.w700, color: gc.accent)),
              ],
            ),
            const SizedBox(height: 4),
            Text(sub, style: AppTheme.f(12, color: gc.textSecondary)),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(100),
              child: LinearProgressIndicator(value: p, minHeight: 6),
            ),
          ],
        ),
      ),
    );
  }
}
