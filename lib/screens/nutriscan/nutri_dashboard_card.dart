import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../l10n/nutriscan_strings.dart';
import '../../models/nutrition.dart';
import '../../state/fit_state.dart';
import '../../state/nutriscan_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui_kit.dart';
import 'auth_sheet.dart';
import 'nutri_profile_sheet.dart';

class NutriDashboardCard extends StatefulWidget {
  const NutriDashboardCard({super.key});

  @override
  State<NutriDashboardCard> createState() => _NutriDashboardCardState();
}

class _NutriDashboardCardState extends State<NutriDashboardCard> {
  @override
  void initState() {
    super.initState();
    nutri.addListener(_onChanged);
  }

  @override
  void dispose() {
    nutri.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final today = DateTime.now();
    final total = fit.totalOn(today);
    final entries = fit.entriesOn(today);
    final goals = fit.goalsFor(today);
    final waterMl = fit.waterOn(today);
    final waterGoal = goals.waterMl > 0 ? goals.waterMl : 2500;
    final targetKcal = goals.kcal > 0 ? goals.kcal : 2000;
    final consumedKcal = total.kcal.round();
    final remainingKcal = targetKcal - consumedKcal;
    final kcalPct = (consumedKcal / targetKcal).clamp(0.0, 1.0);

    bool hasMeal(Meal m) => entries.any((e) => e.meal == m);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SoftCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: gc.accentSoft,
                      borderRadius: BorderRadius.circular(100),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(PhosphorIconsFill.sparkle, size: 13, color: gc.accent),
                        const SizedBox(width: 5),
                        Text(
                          NsCopy.nutriScanBadge,
                          style: AppTheme.f(10.5, weight: FontWeight.w800, color: gc.accent, letterSpacing: 1.1),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: () => showNutriProfileEditSheet(context),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: gc.bgRaised2,
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(PhosphorIconsRegular.slidersHorizontal, size: 13, color: gc.textSecondary),
                          const SizedBox(width: 4),
                          Text(NsCopy.goalsChip, style: AppTheme.f(11, weight: FontWeight.w600, color: gc.textSecondary)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: () => showNutriAuthSheet(context),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: gc.bgRaised2,
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            !nutri.isAuthenticated
                                ? PhosphorIconsRegular.signIn
                                : nutri.hasPermanentSyncFailures ||
                                        nutri.pendingSyncCount > 0 ||
                                        nutri.serverReachable == false
                                    ? PhosphorIconsRegular.cloudSlash
                                    : PhosphorIconsFill.cloudCheck,
                            size: 13,
                            color: nutri.hasPermanentSyncFailures
                                ? gc.danger
                                : (!nutri.isAuthenticated ||
                                        nutri.pendingSyncCount > 0 ||
                                        nutri.serverReachable == false)
                                    ? gc.warn
                                    : gc.sage,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            !nutri.isAuthenticated
                                ? NsCopy.signInChip
                                : nutri.isSyncing
                                    ? NsCopy.syncInProgress
                                    : nutri.pendingSyncCount > 0
                                        ? 'Pending (${nutri.pendingSyncCount})'
                                        : nutri.serverReachable == false
                                            ? 'Offline'
                                            : NsCopy.syncedChip,
                            style: AppTheme.f(
                              11,
                              weight: FontWeight.w600,
                              color: nutri.isAuthenticated &&
                                      !nutri.hasPermanentSyncFailures &&
                                      nutri.pendingSyncCount == 0 &&
                                      nutri.serverReachable != false
                                  ? gc.sage
                                  : gc.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(NsCopy.dailyNutritionKicker, style: kickerStyle(gc)),
                        const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              '$consumedKcal',
                              style: AppTheme.d(32, weight: FontWeight.w800, color: gc.text),
                            ),
                            Text(
                              ' / $targetKcal kcal',
                              style: AppTheme.f(13.5, weight: FontWeight.w600, color: gc.textSecondary),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          remainingKcal >= 0
                              ? '$remainingKcal kcal remaining today'
                              : '${remainingKcal.abs()} kcal over target',
                          style: AppTheme.f(
                            12.5,
                            weight: FontWeight.w600,
                            color: remainingKcal >= 0 ? gc.sage : gc.warn,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 60,
                    height: 60,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CircularProgressIndicator(
                          value: kcalPct,
                          strokeWidth: 6,
                          backgroundColor: gc.bgRaised2,
                          color: gc.accent,
                        ),
                        Text('${(kcalPct * 100).round()}%',
                            style: AppTheme.d(13, weight: FontWeight.w800, color: gc.text)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _macroMini(gc, NsCopy.protein, total.protein, goals.protein.toDouble(), gc.accent),
                  const SizedBox(width: 8),
                  _macroMini(gc, NsCopy.carbs, total.carbs, goals.carbs.toDouble(), gc.brass),
                  const SizedBox(width: 8),
                  _macroMini(gc, NsCopy.fat, total.fat, goals.fat.toDouble(), gc.ember),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  for (final m in [Meal.breakfast, Meal.lunch, Meal.dinner, Meal.snacks]) ...[
                    Expanded(
                      child: GestureDetector(
                        onTap: () => fit.pushRoute('indian-foods'),
                        child: Container(
                          margin: EdgeInsets.only(right: m == Meal.snacks ? 0 : 6),
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                          decoration: BoxDecoration(
                            color: hasMeal(m) ? gc.sage.withValues(alpha: 0.14) : gc.bgRaised2,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: hasMeal(m) ? gc.sage.withValues(alpha: 0.45) : gc.border,
                            ),
                          ),
                          child: Column(
                            children: [
                              Icon(
                                hasMeal(m) ? PhosphorIconsFill.checkCircle : PhosphorIconsRegular.plusCircle,
                                size: 15,
                                color: hasMeal(m) ? gc.sage : gc.textSecondary,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                fit.mealLabel(m),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTheme.f(10.5, weight: FontWeight.w600, color: gc.text),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(color: gc.bgRaised2, borderRadius: BorderRadius.circular(14)),
                child: Row(
                  children: [
                    const Icon(PhosphorIconsFill.drop, size: 18, color: Color(0xFF4CA8E0)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Water: $waterMl / $waterGoal ml',
                            style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.text),
                          ),
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(100),
                            child: LinearProgressIndicator(
                              value: (waterMl / waterGoal).clamp(0.0, 1.0),
                              minHeight: 5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () => fit.addWater(250),
                      child: const Text('+250ml'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 0.96,
          children: [
            _actionTile(gc, PhosphorIconsFill.storefront, NsCopy.marketplaceTile, gc.sage, () => fit.pushRoute('marketplace')),
            _actionTile(gc, PhosphorIconsFill.sparkle, NsCopy.aiRecipeTile, gc.accent, () => fit.pushRoute('ai-recipe')),
            _actionTile(gc, PhosphorIconsFill.chatTeardropText, NsCopy.aiCoachTile, gc.ember, () => fit.pushRoute('ai-coach')),
            _actionTile(gc, PhosphorIconsFill.camera, NsCopy.scanFoodTile, gc.brass, () => fit.pushRoute('scanner')),
            _actionTile(gc, PhosphorIconsFill.bowlFood, NsCopy.indianFoodTile, gc.sage, () => fit.pushRoute('indian-foods')),
            _actionTile(gc, PhosphorIconsFill.basket, NsCopy.pantryTile, gc.accent, () => fit.pushRoute('pantry')),
            _actionTile(gc, PhosphorIconsFill.calendarCheck, NsCopy.diaryPlanTile, gc.textSecondary, fit.goNutrition),
            _actionTile(gc, PhosphorIconsFill.trophy, NsCopy.pointsTile, gc.brass, () => fit.pushRoute('engagement')),
            _actionTile(gc, PhosphorIconsFill.usersThree, NsCopy.familyTile, gc.ember, () => fit.pushRoute('family-premium')),
          ],
        ),
      ],
    );
  }

  Widget _macroMini(GymColors gc, String label, double cur, double target, Color color) {
    final pct = target > 0 ? (cur / target).clamp(0.0, 1.0) : 0.0;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: gc.bgRaised2, borderRadius: BorderRadius.circular(12)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppTheme.f(10.5, weight: FontWeight.w600, color: gc.textSecondary)),
            const SizedBox(height: 3),
            Text('${cur.round()}/${target.round()}g',
                style: AppTheme.d(13.5, weight: FontWeight.w800, color: gc.text)),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(100),
              child: LinearProgressIndicator(value: pct, minHeight: 4, color: color, backgroundColor: gc.bgRaised),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actionTile(GymColors gc, IconData icon, String label, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        decoration: BoxDecoration(
          color: gc.bgRaised,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: gc.border),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: AppTheme.f(11, weight: FontWeight.w700, color: gc.text),
            ),
          ],
        ),
      ),
    );
  }
}
