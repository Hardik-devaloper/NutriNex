import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../l10n/nutriscan_strings.dart';
import '../../models/nutrition.dart';
import '../../models/nutriscan_models.dart';
import '../../services/nutriscan_api.dart';
import '../../state/fit_state.dart';
import '../../state/nutriscan_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/liquid_notch.dart';
import '../../widgets/ui_kit.dart';
import 'auth_sheet.dart';

class IndianFoodScreen extends StatefulWidget {
  const IndianFoodScreen({super.key, this.initialMeal, this.autoLoad = true});

  final Meal? initialMeal;
  final bool autoLoad;

  @override
  State<IndianFoodScreen> createState() => _IndianFoodScreenState();
}

class _IndianFoodScreenState extends State<IndianFoodScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounce;

  List<CatalogFood> _results = [];
  bool _loading = false;
  String? _error;
  String _selectedFilter = 'All';
  late Meal _targetMeal = widget.initialMeal ?? fit.openMeal;

  static const _filters = [
    ('All', ''),
    ('South Indian', 'South Indian'),
    ('North Indian', 'North Indian'),
    ('Breakfast', 'Breakfast'),
    ('Curry / Dal', 'Curry'),
    ('High Protein', 'High-Protein'),
    ('Vegan', 'diet:vegan'),
    ('Vegetarian', 'diet:vegetarian'),
    ('Snacks', 'Snack'),
  ];

  @override
  void initState() {
    super.initState();
    if (widget.autoLoad) _runSearch('a');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () {
      _runSearch(v.trim().isEmpty ? _defaultQueryForFilter() : v.trim());
    });
  }

  String _defaultQueryForFilter() {
    if (_selectedFilter == 'All') return 'a';
    final match = _filters.firstWhere((e) => e.$1 == _selectedFilter, orElse: () => ('All', 'a'));
    if (match.$2.startsWith('diet:') || match.$2.isEmpty) return 'a';
    return match.$2;
  }

  Future<void> _runSearch(String query) async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final match = _filters.firstWhere((e) => e.$1 == _selectedFilter, orElse: () => ('All', ''));
    final filterVal = match.$2;
    final dietFilter = filterVal.startsWith('diet:') ? filterVal.substring(5) : null;
    final catFilter = filterVal.isNotEmpty && !filterVal.startsWith('diet:') ? filterVal : null;

    try {
      final serverItems = await nutri.api.searchFoods(
        query,
        category: catFilter,
        dietaryType: dietFilter,
        limit: 40,
      );
      if (mounted) {
        setState(() {
          _results = serverItems;
          _loading = false;
        });
      }
    } on NutriApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _openFoodDetail(CatalogFood food) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _FoodDetailSheet(
        food: food,
        initialMeal: _targetMeal,
        onLogged: (msg) {
          if (mounted && msg != null) showNotchToast(context, msg);
        },
      ),
    );
  }

  Future<void> _openCustomFoodSheet() async {
    if (!nutri.isAuthenticated) {
      await showNutriAuthSheet(context);
      if (!nutri.isAuthenticated) return;
    }
    if (!mounted) return;
    final created = await showModalBottomSheet<CatalogFood>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _CreateCustomFoodSheet(),
    );
    if (created != null && mounted) {
      setState(() => _results = [created, ..._results]);
      showNotchToast(context, 'Added "${created.name}" to your food catalog');
    }
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: ScreenHeader(
              title: NsCopy.indianCatalogTitle,
              onBack: fit.popRoute,
              actions: [
                TextButton.icon(
                  onPressed: _openCustomFoodSheet,
                  icon: const Icon(PhosphorIconsBold.plus, size: 16),
                  label: const Text(NsCopy.customBtn),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: SearchField(
              controller: _searchCtrl,
              hint: NsCopy.searchFoodsHint,
              onChanged: _onQueryChanged,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: _filters.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final f = _filters[i].$1;
                return ChoiceChip(
                  label: Text(f),
                  selected: _selectedFilter == f,
                  onSelected: (_) {
                    setState(() => _selectedFilter = f);
                    final q = _searchCtrl.text.trim();
                    _runSearch(q.isEmpty ? _defaultQueryForFilter() : q);
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Text(NsCopy.logToKicker, style: kickerStyle(gc)),
                const SizedBox(width: 10),
                for (final m in [Meal.breakfast, Meal.lunch, Meal.dinner, Meal.snacks]) ...[
                  ChoiceChip(
                    label: Text(fit.mealLabel(m), style: AppTheme.f(11.5)),
                    selected: _targetMeal == m,
                    onSelected: (_) => setState(() => _targetMeal = m),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Padding(
                        padding: const EdgeInsets.all(20),
                        child: SoftCard(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(PhosphorIconsRegular.wifiSlash, size: 28, color: gc.warn),
                              const SizedBox(height: 8),
                              Text(NsCopy.searchUnavailableTitle,
                                  style: AppTheme.f(15, weight: FontWeight.w700, color: gc.text)),
                              const SizedBox(height: 6),
                              Text(_error!,
                                  textAlign: TextAlign.center,
                                  style: AppTheme.f(12.5, color: gc.textSecondary)),
                              const SizedBox(height: 12),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  OutlinedButton(
                                    onPressed: () => _runSearch(
                                      _searchCtrl.text.trim().isEmpty ? 'a' : _searchCtrl.text.trim(),
                                    ),
                                    child: const Text(NsCopy.retryBtn),
                                  ),
                                  const SizedBox(width: 10),
                                  FilledButton(
                                    onPressed: fit.goNutrition,
                                    child: const Text(NsCopy.useLocalFoodsBtn),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      )
                    : _results.isEmpty
                        ? Center(
                            child: Text(
                              NsCopy.noCatalogMatch,
                              style: AppTheme.f(13.5, color: gc.textSecondary),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 110),
                            itemCount: _results.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final f = _results[i];
                              final portion = f.defaultPortion;
                              final scale = portion.gramWeight / 100.0;
                              final verified = f.dataConfidence == 'verified';
                              return GestureDetector(
                                onTap: () => _openFoodDetail(f),
                                child: SoftCard(
                                  padding: const EdgeInsets.all(14),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    f.name,
                                                    style: AppTheme.f(15, weight: FontWeight.w700, color: gc.text),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: (verified ? gc.sage : gc.warn).withValues(alpha: 0.14),
                                                    borderRadius: BorderRadius.circular(100),
                                                  ),
                                                  child: Text(
                                                    verified ? 'Verified' : 'Estimate',
                                                    style: AppTheme.f(10,
                                                        weight: FontWeight.w700,
                                                        color: verified ? gc.sage : gc.warn),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            if (f.regionalName != null && f.regionalName!.isNotEmpty) ...[
                                              const SizedBox(height: 2),
                                              Text(f.regionalName!,
                                                  style: AppTheme.f(11.5, color: gc.textTertiary)),
                                            ],
                                            const SizedBox(height: 4),
                                            Text(
                                              '1 ${portion.unitName} (${portion.gramWeight.round()}g) • '
                                              '${(f.caloriesPer100g * scale).round()} kcal • '
                                              'P ${(f.proteinPer100g * scale).toStringAsFixed(1)}g',
                                              style: AppTheme.f(12, color: gc.textSecondary),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Icon(PhosphorIconsBold.plusCircle, color: gc.accent, size: 22),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}

class _FoodDetailSheet extends StatefulWidget {
  const _FoodDetailSheet({
    required this.food,
    required this.initialMeal,
    required this.onLogged,
  });

  final CatalogFood food;
  final Meal initialMeal;
  final ValueChanged<String?> onLogged;

  @override
  State<_FoodDetailSheet> createState() => _FoodDetailSheetState();
}

class _FoodDetailSheetState extends State<_FoodDetailSheet> {
  late CatalogPortion _portion = widget.food.defaultPortion;
  double _qty = 1.0;
  late Meal _meal = widget.initialMeal;
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final f = widget.food;
    final grams = _portion.gramWeight * _qty;
    final scale = grams / 100.0;
    final portions = f.portions.isNotEmpty
        ? f.portions
        : [
            CatalogPortion(
              id: 0,
              foodId: f.id,
              unitName: '100g',
              gramWeight: 100,
              description: '100g standard basis',
              isDefault: true,
            ),
          ];

    return AppSheet(
      children: [
        Text(f.name, style: AppTheme.f(20, weight: FontWeight.w800, color: gc.text)),
        if (f.regionalName != null && f.regionalName!.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(f.regionalName!, style: AppTheme.f(13, color: gc.textSecondary)),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _chip(gc, f.category),
            _chip(gc, f.dietaryType),
            _chip(gc, f.dataConfidence == 'verified' ? 'Catalog Verified' : 'Estimated'),
            _chip(gc, f.dataSource),
          ],
        ),
        if (f.sourceAttribution != null) ...[
          const SizedBox(height: 8),
          Text(f.sourceAttribution!, style: AppTheme.f(11.5, color: gc.textTertiary)),
        ],
        const SizedBox(height: 16),
        Text('SERVING SIZE (${grams.round()}g)', style: kickerStyle(gc)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _portion.unitName,
                decoration: InputDecoration(
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                items: [
                  for (final p in portions)
                    DropdownMenuItem(
                      value: p.unitName,
                      child: Text('${p.unitName} (${p.gramWeight.round()}g)'),
                    ),
                ],
                onChanged: (v) {
                  final next = portions.firstWhere((p) => p.unitName == v, orElse: () => _portion);
                  setState(() => _portion = next);
                },
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              onPressed: _qty > 0.5 ? () => setState(() => _qty = (_qty - 0.5).clamp(0.5, 20.0)) : null,
              icon: const Icon(PhosphorIconsRegular.minusCircle),
            ),
            Text(_qty.toStringAsFixed(_qty == _qty.roundToDouble() ? 0 : 1),
                style: AppTheme.f(16, weight: FontWeight.w800, color: gc.text)),
            IconButton(
              onPressed: () => setState(() => _qty = (_qty + 0.5).clamp(0.5, 20.0)),
              icon: const Icon(PhosphorIconsRegular.plusCircle),
            ),
          ],
        ),
        const SizedBox(height: 14),
        SoftCard(
          color: gc.bgRaised2,
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _stat(gc, 'Calories', '${(f.caloriesPer100g * scale).round()} kcal'),
                  _stat(gc, 'Protein', '${(f.proteinPer100g * scale).toStringAsFixed(1)} g'),
                  _stat(gc, 'Carbs', '${(f.carbsPer100g * scale).toStringAsFixed(1)} g'),
                  _stat(gc, 'Fat', '${(f.fatPer100g * scale).toStringAsFixed(1)} g'),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _stat(
                    gc,
                    NsCopy.fiber,
                    f.fiberPer100g != null ? '${(f.fiberPer100g! * scale).toStringAsFixed(1)} g' : 'Unknown',
                  ),
                  _stat(
                    gc,
                    NsCopy.sugar,
                    f.sugarPer100g != null ? '${(f.sugarPer100g! * scale).toStringAsFixed(1)} g' : 'Unknown',
                  ),
                  _stat(
                    gc,
                    NsCopy.sodium,
                    f.sodiumMgPer100g != null ? '${(f.sodiumMgPer100g! * scale).round()} mg' : 'Unknown',
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final m in [Meal.breakfast, Meal.lunch, Meal.dinner, Meal.snacks])
              ChoiceChip(
                label: Text(fit.mealLabel(m)),
                selected: _meal == m,
                onSelected: (_) => setState(() => _meal = m),
              ),
          ],
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 48,
          child: FilledButton.icon(
            onPressed: _saving
                ? null
                : () async {
                    setState(() => _saving = true);
                    final note = await nutri.logCatalogFood(
                      food: f,
                      portionQuantity: _qty,
                      portion: _portion,
                      meal: _meal,
                    );
                    if (mounted) {
                      Navigator.of(context).pop();
                      widget.onLogged(note ?? 'Added ${f.name} to ${fit.mealLabel(_meal)}');
                    }
                  },
            icon: const Icon(PhosphorIconsFill.checkCircle),
            label: const Text(NsCopy.addToDiaryBtn),
          ),
        ),
      ],
    );
  }

  Widget _chip(GymColors gc, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(color: gc.bgRaised2, borderRadius: BorderRadius.circular(100)),
        child: Text(text, style: AppTheme.f(11, weight: FontWeight.w600, color: gc.textSecondary)),
      );

  Widget _stat(GymColors gc, String label, String val) => Column(
        children: [
          Text(val, style: AppTheme.d(14, weight: FontWeight.w800, color: gc.text)),
          const SizedBox(height: 2),
          Text(label, style: AppTheme.f(10.5, color: gc.textSecondary)),
        ],
      );
}

class _CreateCustomFoodSheet extends StatefulWidget {
  const _CreateCustomFoodSheet();

  @override
  State<_CreateCustomFoodSheet> createState() => _CreateCustomFoodSheetState();
}

class _CreateCustomFoodSheetState extends State<_CreateCustomFoodSheet> {
  final _name = TextEditingController();
  final _regional = TextEditingController();
  final _kcal = TextEditingController(text: '160');
  final _pro = TextEditingController(text: '6');
  final _carbs = TextEditingController(text: '24');
  final _fat = TextEditingController(text: '4');
  final _unit = TextEditingController(text: 'katori');
  final _grams = TextEditingController(text: '150');
  String _diet = 'vegetarian';
  bool _saving = false;
  String? _err;

  @override
  void dispose() {
    _name.dispose();
    _regional.dispose();
    _kcal.dispose();
    _pro.dispose();
    _carbs.dispose();
    _fat.dispose();
    _unit.dispose();
    _grams.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.length < 2) {
      setState(() => _err = 'Enter a food name (at least 2 characters).');
      return;
    }
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      final created = await nutri.api.createCustomFood(
        name: name,
        regionalName: _regional.text,
        category: 'Custom Indian Food',
        dietaryType: _diet,
        caloriesPer100g: double.tryParse(_kcal.text) ?? 0,
        proteinPer100g: double.tryParse(_pro.text) ?? 0,
        carbsPer100g: double.tryParse(_carbs.text) ?? 0,
        fatPer100g: double.tryParse(_fat.text) ?? 0,
        servingUnitName: _unit.text.trim().isEmpty ? 'serving' : _unit.text.trim(),
        servingGramWeight: (double.tryParse(_grams.text) ?? 100).clamp(1, 2000),
      );
      if (mounted) Navigator.of(context).pop(created);
    } catch (e) {
      if (mounted) setState(() => _err = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return AppSheet(
      children: [
        Text(NsCopy.createCustomFoodTitle, style: AppTheme.f(20, weight: FontWeight.w800, color: gc.text)),
        const SizedBox(height: 6),
        Text(
          NsCopy.customFoodNote,
          style: AppTheme.f(12, color: gc.textSecondary),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _name,
          decoration: InputDecoration(
            labelText: 'Food Name (e.g. Homemade Ragi Dosa)',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _regional,
          decoration: InputDecoration(
            labelText: 'Regional Name (optional)',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _kcal,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: 'Kcal / 100g', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _pro,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: 'Protein g', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _carbs,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: 'Carbs g', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _fat,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: 'Fat g', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _unit,
                decoration: InputDecoration(labelText: 'Serving unit', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _grams,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: 'Serving grams', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: _diet,
          decoration: InputDecoration(labelText: 'Dietary Type', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
          items: const [
            DropdownMenuItem(value: 'vegetarian', child: Text(NsCopy.vegetarian)),
            DropdownMenuItem(value: 'vegan', child: Text(NsCopy.vegan)),
            DropdownMenuItem(value: 'eggetarian', child: Text(NsCopy.eggetarian)),
            DropdownMenuItem(value: 'non_veg', child: Text(NsCopy.nonVeg)),
          ],
          onChanged: (v) => setState(() => _diet = v ?? 'vegetarian'),
        ),
        if (_err != null) ...[
          const SizedBox(height: 10),
          Text(_err!, style: AppTheme.f(12.5, color: gc.danger)),
        ],
        const SizedBox(height: 14),
        SizedBox(
          height: 46,
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving...' : NsCopy.saveCustomFoodBtn),
          ),
        ),
      ],
    );
  }
}
