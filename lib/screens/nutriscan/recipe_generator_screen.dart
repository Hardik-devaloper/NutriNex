import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../l10n/nutriscan_strings.dart';
import '../../models/nutrition.dart';
import '../../models/nutriscan_models.dart';
import '../../state/fit_state.dart';
import '../../state/nutriscan_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/liquid_notch.dart';
import '../../widgets/ui_kit.dart';
import 'auth_sheet.dart';

class AiRecipeGeneratorScreen extends StatefulWidget {
  const AiRecipeGeneratorScreen({
    super.key,
    this.initialIngredients = const [],
    this.initialRecipe,
    this.onBack,
  });

  final List<String> initialIngredients;
  final GeneratedRecipe? initialRecipe;
  final VoidCallback? onBack;

  @override
  State<AiRecipeGeneratorScreen> createState() => _AiRecipeGeneratorScreenState();
}

class _AiRecipeGeneratorScreenState extends State<AiRecipeGeneratorScreen> {
  final TextEditingController _ingCtrl = TextEditingController();
  final TextEditingController _budgetCtrl = TextEditingController(text: '150');
  final TextEditingController _notesCtrl = TextEditingController();

  late final List<String> _ingredients = [
    ...widget.initialIngredients,
    if (widget.initialIngredients.isEmpty) ...['Paneer', 'Spinach', 'Onion'],
  ];

  String _cuisine = 'Indian';
  String _mealType = 'dinner';
  int _servings = 2;
  int _maxTime = 30;
  bool _generating = false;
  bool _saving = false;
  bool _loggingServing = false;
  String? _error;
  late GeneratedRecipe? _generated = widget.initialRecipe;

  static const _quickPantry = [
    'Paneer',
    'Moong Dal',
    'Toor Dal',
    'Tomato',
    'Oats',
    'Curd',
    'Chickpeas',
    'Potato',
    'Chicken Breast',
    'Rice',
  ];

  static const _cuisines = [
    'Indian',
    'South Indian',
    'North Indian',
    'High-Protein Home',
    'Quick Breakfast',
  ];

  @override
  void initState() {
    super.initState();
    nutri.addListener(_onState);
  }

  @override
  void dispose() {
    nutri.removeListener(_onState);
    _ingCtrl.dispose();
    _budgetCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _onState() {
    if (mounted) setState(() {});
  }

  void _addIngredient(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty) return;
    if (!_ingredients.any((e) => e.toLowerCase() == clean.toLowerCase())) {
      setState(() => _ingredients.add(clean));
    }
    _ingCtrl.clear();
  }

  void _usePantry() {
    if (nutri.pantryItems.isEmpty) {
      showNotchToast(context, 'Pantry is empty — add items in Smart Pantry first');
      return;
    }
    setState(() {
      for (final p in nutri.pantryItems) {
        if (!_ingredients.any((e) => e.toLowerCase() == p.name.toLowerCase())) {
          _ingredients.add(p.name);
        }
      }
    });
    showNotchToast(context, 'Loaded ${nutri.pantryItems.length} pantry ingredients');
  }

  Future<void> _generate() async {
    if (_ingredients.isEmpty) {
      setState(() => _error = 'Add at least 1 ingredient available in your kitchen.');
      return;
    }
    if (!nutri.isAuthenticated) {
      await showNutriAuthSheet(context);
      if (!nutri.isAuthenticated) return;
    }

    setState(() {
      _generating = true;
      _error = null;
    });
    try {
      final recipe = await nutri.api.generateRecipe(
        availableIngredients: _ingredients,
        preferredCuisines: [_cuisine],
        maxPrepTimeMinutes: _maxTime,
        servings: _servings,
        mealType: _mealType,
        budgetInr: _budgetCtrl.text,
        notes: _notesCtrl.text,
      );
      if (mounted) {
        setState(() => _generated = recipe);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _saveRecipe(GeneratedRecipe recipe) async {
    setState(() => _saving = true);
    try {
      final saved = await nutri.saveGeneratedRecipe(recipe);
      if (mounted) {
        setState(() => _generated = saved);
        showNotchToast(context, 'Saved "${recipe.title}" to Cookbook & Plans');
      }
    } catch (e) {
      if (mounted) showNotchToast(context, 'Save failed: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addToGrocery(GeneratedRecipe recipe, {bool missingOnly = false}) async {
    final added = await nutri.addRecipeIngredientsToGrocery(recipe, missingOnly: missingOnly);
    if (mounted) {
      showNotchToast(
        context,
        added > 0
            ? 'Added $added ingredient${added == 1 ? '' : 's'} to Grocery List'
            : 'Ingredients are already on your Grocery List',
      );
    }
  }

  Future<void> _logOneServing(GeneratedRecipe recipe) async {
    if (_loggingServing) return;
    final m = recipe.perServingMacros;
    if (m == null || (m.calories ?? 0) <= 0) {
      showNotchToast(context, 'Calculated per-serving macros unavailable to log');
      return;
    }
    final meal = switch (_mealType) {
      'breakfast' => Meal.breakfast,
      'lunch' => Meal.lunch,
      'snack' => Meal.snacks,
      _ => Meal.dinner,
    };
    setState(() => _loggingServing = true);
    try {
      final note = await nutri.logGeneratedRecipeServing(recipe: recipe, meal: meal);
      if (mounted) {
        showNotchToast(
          context,
          note ?? 'Logged 1 serving (${(m.calories ?? 0).round()} kcal) & synced to Diary',
        );
      }
    } finally {
      if (mounted) setState(() => _loggingServing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 120),
        children: [
          ScreenHeader(
            title: NsCopy.recipeStudioTitle,
            onBack: widget.onBack ?? fit.popRoute,
            actions: [
              IconButton(
                icon: Icon(
                  nutri.isAuthenticated ? PhosphorIconsFill.userCheck : PhosphorIconsRegular.userCircle,
                  color: nutri.isAuthenticated ? gc.sage : gc.textSecondary,
                ),
                onPressed: () => showNutriAuthSheet(context),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            NsCopy.recipeStudioIntro,
            style: AppTheme.f(13, color: gc.textSecondary, height: 1.4),
          ),
          const SizedBox(height: 16),
          SoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(NsCopy.availIngredientsKicker, style: kickerStyle(gc)),
                    TextButton.icon(
                      onPressed: _usePantry,
                      icon: const Icon(PhosphorIconsRegular.basket, size: 16),
                      label: Text('Use Pantry (${nutri.pantryItems.length})'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ingCtrl,
                        onSubmitted: _addIngredient,
                        style: AppTheme.f(14, color: gc.text),
                        decoration: InputDecoration(
                          hintText: NsCopy.ingHint,
                          isDense: true,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: () => _addIngredient(_ingCtrl.text),
                      icon: const Icon(PhosphorIconsBold.plus, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (_ingredients.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final ing in _ingredients)
                        InputChip(
                          label: Text(ing),
                          onDeleted: () => setState(() => _ingredients.remove(ing)),
                        ),
                    ],
                  ),
                const SizedBox(height: 10),
                Text(NsCopy.quickAddKicker, style: kickerStyle(gc)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final item in _quickPantry)
                      ActionChip(
                        label: Text('+ $item', style: AppTheme.f(11.5, color: gc.textSecondary)),
                        onPressed: () => _addIngredient(item),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(NsCopy.prefsLimitsKicker, style: kickerStyle(gc)),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final c in _cuisines) ...[
                        ChoiceChip(
                          label: Text(c),
                          selected: _cuisine == c,
                          onSelected: (_) => setState(() => _cuisine = c),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _mealType,
                        decoration: InputDecoration(
                          labelText: 'Meal',
                          isDense: true,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'breakfast', child: Text(NsCopy.breakfastOpt)),
                          DropdownMenuItem(value: 'lunch', child: Text(NsCopy.lunchOpt)),
                          DropdownMenuItem(value: 'dinner', child: Text(NsCopy.dinnerOpt)),
                          DropdownMenuItem(value: 'snack', child: Text(NsCopy.snackOpt)),
                        ],
                        onChanged: (v) => setState(() => _mealType = v ?? 'dinner'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _budgetCtrl,
                        keyboardType: TextInputType.number,
                        style: AppTheme.f(14, color: gc.text),
                        decoration: InputDecoration(
                          labelText: 'Budget (INR)',
                          isDense: true,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Text(NsCopy.servingsColon, style: AppTheme.f(13, weight: FontWeight.w600, color: gc.textSecondary)),
                          IconButton(
                            onPressed: _servings > 1 ? () => setState(() => _servings--) : null,
                            icon: const Icon(PhosphorIconsRegular.minusCircle, size: 20),
                          ),
                          Text('$_servings', style: AppTheme.f(15, weight: FontWeight.w800, color: gc.text)),
                          IconButton(
                            onPressed: _servings < 8 ? () => setState(() => _servings++) : null,
                            icon: const Icon(PhosphorIconsRegular.plusCircle, size: 20),
                          ),
                        ],
                      ),
                    ),
                    DropdownButton<int>(
                      value: _maxTime,
                      items: const [
                        DropdownMenuItem(value: 15, child: Text(NsCopy.min15)),
                        DropdownMenuItem(value: 30, child: Text(NsCopy.min30)),
                        DropdownMenuItem(value: 45, child: Text(NsCopy.min45)),
                        DropdownMenuItem(value: 60, child: Text(NsCopy.min60)),
                      ],
                      onChanged: (v) => setState(() => _maxTime = v ?? 30),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _notesCtrl,
                  style: AppTheme.f(13.5, color: gc.text),
                  decoration: InputDecoration(
                    hintText: NsCopy.optionalNotesHint,
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 14),
                if (nutri.profile != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      'Active guards: ${nutri.profile!.dietaryPreference.toUpperCase()}'
                      '${nutri.profile!.allergies.isEmpty ? '' : ' • No ${nutri.profile!.allergies.join(', ')}'}',
                      style: AppTheme.f(12, weight: FontWeight.w600, color: gc.sage),
                    ),
                  ),
                SizedBox(
                  height: 48,
                  child: FilledButton.icon(
                    onPressed: _generating ? null : _generate,
                    icon: _generating
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(PhosphorIconsFill.sparkle),
                    label: Text(_generating ? NsCopy.generatingRecipeBtn : NsCopy.generateRecipeBtn),
                  ),
                ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            SoftCard(
              color: gc.danger.withValues(alpha: 0.1),
              borderColor: gc.danger.withValues(alpha: 0.4),
              child: Text(_error!, style: AppTheme.f(13, weight: FontWeight.w600, color: gc.danger)),
            ),
          ],
          if (_generated != null) ...[
            const SizedBox(height: 18),
            _buildRecipeCard(gc, _generated!),
          ],
          if (nutri.savedRecipes.isNotEmpty) ...[
            const SizedBox(height: 22),
            Text('SAVED COOKBOOK (${nutri.savedRecipes.length})', style: kickerStyle(gc)),
            const SizedBox(height: 10),
            for (final saved in nutri.savedRecipes) ...[
              SoftCard(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _generated = saved),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(saved.title, style: AppTheme.f(15, weight: FontWeight.w700, color: gc.text)),
                            const SizedBox(height: 3),
                            Text(
                              '${saved.cuisine ?? 'Home'} • ${saved.servings} servings'
                              '${saved.perServingMacros?.calories != null ? ' • ${saved.perServingMacros!.calories!.round()} kcal/srv' : ''}',
                              style: AppTheme.f(12, color: gc.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => setState(() => _generated = saved),
                      icon: Icon(PhosphorIconsRegular.eye, color: gc.accent, size: 19),
                    ),
                    IconButton(
                      onPressed: () => nutri.removeSavedRecipe(saved),
                      icon: Icon(PhosphorIconsRegular.trash, color: gc.textTertiary, size: 19),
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

  Widget _buildRecipeCard(GymColors gc, GeneratedRecipe r) {
    final m = r.perServingMacros;
    final confColor = !r.isPartialEstimate && r.dataConfidence != 'estimated'
        ? gc.accent
        : (m != null ? gc.warn : gc.danger);
    final confLabel = !r.isPartialEstimate && (r.dataConfidence == 'calculated' || r.dataConfidence == 'verified')
        ? NsCopy.verifiedCalcBadge
        : (r.isPartialEstimate ? NsCopy.partialEstimateBadge : NsCopy.estimatedOnlyBadge);
    final prefix = r.isPartialEstimate ? '~' : '';

    return SoftCard(
      borderColor: (r.allergenSafe && r.dietarySafe)
          ? gc.sage.withValues(alpha: 0.45)
          : gc.danger.withValues(alpha: 0.6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: (r.allergenSafe && r.dietarySafe ? gc.sage : gc.danger).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(100),
                ),
                child: Text(
                  (r.allergenSafe && r.dietarySafe)
                      ? 'ALLERGY & DIET VALIDATED'
                      : 'SAFETY WARNING',
                  style: AppTheme.f(10.5,
                      weight: FontWeight.w800,
                      color: (r.allergenSafe && r.dietarySafe) ? gc.sage : gc.danger),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: gc.bgRaised2,
                  borderRadius: BorderRadius.circular(100),
                ),
                child: Text(
                  confLabel,
                  style: AppTheme.f(10.5,
                      weight: FontWeight.w700,
                      color: confColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(r.title, style: AppTheme.f(21, weight: FontWeight.w800, color: gc.text)),
          if (r.description != null && r.description!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(r.description!, style: AppTheme.f(13, color: gc.textSecondary)),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _pill(gc, PhosphorIconsRegular.users, '${r.servings} servings'),
              if ((r.prepTimeMinutes ?? 0) + (r.cookTimeMinutes ?? 0) > 0)
                _pill(gc, PhosphorIconsRegular.timer, '${(r.prepTimeMinutes ?? 0) + (r.cookTimeMinutes ?? 0)} min'),
              if (r.estimatedCostInr != null && r.estimatedCostInr!.isNotEmpty)
                _pill(gc, PhosphorIconsRegular.currencyInr, r.estimatedCostInr!),
              _pill(
                gc,
                PhosphorIconsRegular.checkCircle,
                '${r.verifiedIngredientCount} verified • ${r.unresolvedIngredientCount} unresolved',
              ),
            ],
          ),
          if (r.safetyWarnings.isNotEmpty || r.detectedAllergens.isNotEmpty) ...[
            const SizedBox(height: 12),
            SoftCard(
              padding: const EdgeInsets.all(12),
              color: gc.warn.withValues(alpha: 0.12),
              borderColor: gc.warn.withValues(alpha: 0.4),
              child: Text(
                [...r.detectedAllergens.map((a) => 'Allergen detected: $a'), ...r.safetyWarnings].join('\n'),
                style: AppTheme.f(12.5, weight: FontWeight.w600, color: gc.warn),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Text(
            r.isPartialEstimate ? NsCopy.partialNutritionKicker : NsCopy.perServingKicker,
            style: kickerStyle(gc),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _macroBox(
                gc,
                'Kcal',
                m?.calories != null ? '$prefix${m!.calories!.round()}' : 'Unknown',
              ),
              const SizedBox(width: 8),
              _macroBox(
                gc,
                NsCopy.protein,
                m?.protein != null ? '$prefix${m!.protein!.toStringAsFixed(1)}g' : 'Unknown',
              ),
              const SizedBox(width: 8),
              _macroBox(
                gc,
                NsCopy.carbs,
                m?.carbs != null ? '$prefix${m!.carbs!.toStringAsFixed(1)}g' : 'Unknown',
              ),
              const SizedBox(width: 8),
              _macroBox(
                gc,
                NsCopy.fat,
                m?.fat != null ? '$prefix${m!.fat!.toStringAsFixed(1)}g' : 'Unknown',
              ),
            ],
          ),
          if (r.isPartialEstimate) ...[
            const SizedBox(height: 8),
            Text(
              NsCopy.partialDisclaimer,
              style: AppTheme.f(11.5, color: gc.warn, height: 1.35),
            ),
          ],
          if (r.nutritionExplanation != null && r.nutritionExplanation!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(r.nutritionExplanation!, style: AppTheme.f(12.5, color: gc.textSecondary, height: 1.4)),
          ],
          const SizedBox(height: 14),
          Text(NsCopy.ingredientsKicker, style: kickerStyle(gc)),
          const SizedBox(height: 6),
          for (final ing in r.ingredients)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(
                    ing.isMissing ? PhosphorIconsRegular.shoppingCart : PhosphorIconsFill.checkCircle,
                    size: 16,
                    color: ing.isMissing ? gc.warn : gc.sage,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${ing.quantity.toStringAsFixed(ing.quantity == ing.quantity.roundToDouble() ? 0 : 1)} ${ing.unit} ${ing.name}'
                      '${ing.gramWeight != null ? ' (${ing.gramWeight!.round()}g)' : ''}',
                      style: AppTheme.f(13.5, color: gc.text),
                    ),
                  ),
                  if (ing.inCatalog)
                    Text(NsCopy.catalogTag, style: AppTheme.f(10.5, weight: FontWeight.w700, color: gc.accent)),
                ],
              ),
            ),
          if (r.unresolvedIngredients.isNotEmpty) ...[
            const SizedBox(height: 10),
            SoftCard(
              padding: const EdgeInsets.all(12),
              color: gc.warn.withValues(alpha: 0.1),
              borderColor: gc.warn.withValues(alpha: 0.35),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${NsCopy.unresolvedWarningTitle} (${r.unresolvedIngredientCount})',
                    style: AppTheme.f(12, weight: FontWeight.w800, color: gc.warn),
                  ),
                  const SizedBox(height: 4),
                  for (final msg in r.unresolvedIngredients)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '• $msg',
                        style: AppTheme.f(11.5, color: gc.textSecondary, height: 1.35),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          Text(NsCopy.stepsKicker, style: kickerStyle(gc)),
          const SizedBox(height: 6),
          for (var i = 0; i < r.instructions.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                '${i + 1}. ${r.instructions[i]}',
                style: AppTheme.f(13.5, color: gc.text, height: 1.4),
              ),
            ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _saving ? null : () => _saveRecipe(r),
                icon: const Icon(PhosphorIconsFill.bookmarkSimple, size: 17),
                label: Text(_saving ? 'Saving...' : 'Save Recipe'),
              ),
              OutlinedButton.icon(
                onPressed: () => _addToGrocery(r, missingOnly: r.missingIngredients.isNotEmpty),
                icon: const Icon(PhosphorIconsRegular.shoppingBag, size: 17),
                label: Text(r.missingIngredients.isNotEmpty
                    ? 'Add Missing to Grocery (${r.missingIngredients.length})'
                    : 'Add Ingredients to Grocery'),
              ),
              OutlinedButton.icon(
                onPressed: _loggingServing ? null : () => _logOneServing(r),
                icon: const Icon(PhosphorIconsRegular.plusCircle, size: 17),
                label: Text(_loggingServing ? 'Logging...' : NsCopy.logOneServingBtn),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pill(GymColors gc, IconData icon, String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: gc.bgRaised2, borderRadius: BorderRadius.circular(100)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: gc.textSecondary),
            const SizedBox(width: 5),
            Text(label, style: AppTheme.f(12, weight: FontWeight.w600, color: gc.textSecondary)),
          ],
        ),
      );

  Widget _macroBox(GymColors gc, String label, String value) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          decoration: BoxDecoration(color: gc.bgRaised2, borderRadius: BorderRadius.circular(12)),
          child: Column(
            children: [
              Text(value, style: AppTheme.d(15, weight: FontWeight.w800, color: gc.text)),
              const SizedBox(height: 2),
              Text(label, style: AppTheme.f(10.5, weight: FontWeight.w600, color: gc.textSecondary)),
            ],
          ),
        ),
      );
}
