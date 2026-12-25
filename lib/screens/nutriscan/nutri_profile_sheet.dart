import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../l10n/nutriscan_strings.dart';
import '../../models/nutriscan_models.dart';
import '../../state/fit_state.dart';
import '../../state/nutriscan_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/liquid_notch.dart';
import '../../widgets/ui_kit.dart';
import 'auth_sheet.dart';

Future<void> showNutriProfileEditSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _NutriProfileSheet(),
  );
}

class _NutriProfileSheet extends StatefulWidget {
  const _NutriProfileSheet();

  @override
  State<_NutriProfileSheet> createState() => _NutriProfileSheetState();
}

class _NutriProfileSheetState extends State<_NutriProfileSheet> {
  late final TextEditingController _age = TextEditingController(
    text: (nutri.profile?.age ?? (fit.profile.age > 0 ? fit.profile.age : 25)).toString(),
  );
  late final TextEditingController _height = TextEditingController(
    text: (nutri.profile?.heightCm ?? (fit.profile.heightCm > 0 ? fit.profile.heightCm : 172)).round().toString(),
  );
  late final TextEditingController _weight = TextEditingController(
    text: (nutri.profile?.weightKg ?? (fit.profile.weightKg > 0 ? fit.profile.weightKg : 70)).toStringAsFixed(1),
  );
  late final TextEditingController _allergyInput = TextEditingController();

  late String _gender = NutriContractMappers.normalizeGender(nutri.profile?.gender ?? 'male');
  late String _diet = NutriContractMappers.normalizeDietPreference(
    nutri.profile?.dietaryPreference ?? 'vegetarian',
  );
  late String _activity = NutriContractMappers.normalizeActivityLevel(
    nutri.profile?.activityLevel ?? 'moderately_active',
  );
  late String _goal = NutriContractMappers.normalizeFitnessGoal(
    nutri.profile?.fitnessGoal ?? 'maintenance',
  );
  late final List<String> _allergies = [...(nutri.profile?.allergies ?? const <String>[])];
  late bool _consent = nutri.profile?.healthDataConsent ?? true;
  bool _saving = false;
  String? _err;

  static const _commonAllergies = ['peanut', 'tree_nut', 'dairy', 'gluten', 'soy', 'egg', 'shellfish'];

  @override
  void dispose() {
    _age.dispose();
    _height.dispose();
    _weight.dispose();
    _allergyInput.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final age = int.tryParse(_age.text.trim()) ?? 25;
    final height = double.tryParse(_height.text.trim()) ?? 172.0;
    final weight = double.tryParse(_weight.text.trim()) ?? 70.0;

    final ageError = NutriContractMappers.validateAdultAge(age);
    if (ageError != null) {
      setState(() => _err = ageError);
      return;
    }
    if (height < 50 || height > 260) {
      setState(() => _err = 'Height must be between 50 and 260 cm.');
      return;
    }
    if (weight < 20 || weight > 400) {
      setState(() => _err = 'Weight must be between 20 and 400 kg.');
      return;
    }

    fit.updateProfile(
      ageDelta: age - fit.profile.age,
      heightDelta: height - fit.profile.heightCm,
      weightDelta: weight - fit.profile.weightKg,
      sex: _gender == 'female' ? 'female' : 'male',
    );

    if (!nutri.isAuthenticated) {
      if (mounted) {
        Navigator.of(context).pop();
        showNotchToast(context, 'Updated local targets. Sign in to sync NutriScan profile.');
      }
      return;
    }

    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      final p = await nutri.saveRemoteProfile(
        age: age,
        heightCm: height,
        weightKg: weight,
        gender: _gender,
        dietaryPreference: _diet,
        activityLevel: _activity,
        fitnessGoal: _goal,
        allergies: _allergies,
        healthDataConsent: _consent,
      );
      if (mounted) {
        Navigator.of(context).pop();
        showNotchToast(
          context,
          'Saved profile • Daily target: ${p.estimatedDailyCalories ?? fit.activeGoals.kcal} kcal',
        );
      }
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
        Row(
          children: [
            Expanded(
              child: Text(NsCopy.profEditTitle,
                  style: AppTheme.f(19, weight: FontWeight.w800, color: gc.text)),
            ),
            if (!nutri.isAuthenticated)
              TextButton(
                onPressed: () => showNutriAuthSheet(context),
                child: const Text(NsCopy.signInChip),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _age,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: 'Age', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _height,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: 'Height (cm)', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _weight,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: 'Weight (kg)', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _gender,
                decoration: InputDecoration(labelText: 'Gender', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                items: const [
                  DropdownMenuItem(value: 'male', child: Text(NsCopy.male)),
                  DropdownMenuItem(value: 'female', child: Text(NsCopy.female)),
                  DropdownMenuItem(value: 'other', child: Text(NsCopy.other)),
                  DropdownMenuItem(value: 'prefer_not_to_say', child: Text(NsCopy.preferNotToSay)),
                ],
                onChanged: (v) => setState(() => _gender = v ?? 'male'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _diet,
                decoration: InputDecoration(labelText: 'Diet', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                items: const [
                  DropdownMenuItem(value: 'vegetarian', child: Text(NsCopy.vegetarian)),
                  DropdownMenuItem(value: 'vegan', child: Text(NsCopy.vegan)),
                  DropdownMenuItem(value: 'eggitarian', child: Text(NsCopy.eggetarian)),
                  DropdownMenuItem(value: 'omnivore', child: Text(NsCopy.nonVeg)),
                  DropdownMenuItem(value: 'pescatarian', child: Text(NsCopy.pescatarian)),
                  DropdownMenuItem(value: 'keto', child: Text(NsCopy.keto)),
                  DropdownMenuItem(value: 'other', child: Text(NsCopy.other)),
                ],
                onChanged: (v) => setState(() => _diet = v ?? 'vegetarian'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _activity,
          decoration: InputDecoration(labelText: 'Activity Level', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
          items: const [
            DropdownMenuItem(value: 'sedentary', child: Text(NsCopy.sedentary)),
            DropdownMenuItem(value: 'lightly_active', child: Text(NsCopy.lightlyActive)),
            DropdownMenuItem(value: 'moderately_active', child: Text(NsCopy.moderatelyActive)),
            DropdownMenuItem(value: 'very_active', child: Text(NsCopy.veryActive)),
          ],
          onChanged: (v) => setState(() => _activity = v ?? 'moderately_active'),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _goal,
          decoration: InputDecoration(labelText: 'Nutrition Goal', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
          items: const [
            DropdownMenuItem(value: 'weight_loss', child: Text(NsCopy.fatLoss)),
            DropdownMenuItem(value: 'maintenance', child: Text(NsCopy.maintenance)),
            DropdownMenuItem(value: 'muscle_gain', child: Text(NsCopy.muscleGain)),
            DropdownMenuItem(value: 'healthy_lifestyle', child: Text(NsCopy.athleticPerformance)),
          ],
          onChanged: (v) => setState(() => _goal = v ?? 'maintenance'),
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _consent,
          onChanged: (v) => setState(() => _consent = v),
          title: Text(NsCopy.allergyConsentTitle, style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text)),
          subtitle: Text(NsCopy.allergyConsentSub,
              style: AppTheme.f(11.5, color: gc.textSecondary)),
        ),
        if (_consent) ...[
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final a in _commonAllergies)
                FilterChip(
                  label: Text(a),
                  selected: _allergies.contains(a),
                  onSelected: (on) {
                    setState(() {
                      if (on) {
                        _allergies.add(a);
                      } else {
                        _allergies.remove(a);
                      }
                    });
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _allergyInput,
                  decoration: InputDecoration(
                    hintText: NsCopy.allergyInputHint,
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              IconButton(
                onPressed: () {
                  final v = _allergyInput.text.trim().toLowerCase();
                  if (v.isNotEmpty && !_allergies.contains(v)) {
                    setState(() => _allergies.add(v));
                  }
                  _allergyInput.clear();
                },
                icon: const Icon(PhosphorIconsBold.plusCircle),
              ),
            ],
          ),
        ],
        if (_err != null) ...[
          const SizedBox(height: 10),
          Text(_err!, style: AppTheme.f(12.5, color: gc.danger)),
        ],
        const SizedBox(height: 16),
        SizedBox(
          height: 48,
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? NsCopy.savingProfileBtn : NsCopy.saveProfileBtn),
          ),
        ),
      ],
    );
  }
}
