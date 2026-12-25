import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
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

class AiFoodScannerScreen extends StatefulWidget {
  const AiFoodScannerScreen({super.key});

  @override
  State<AiFoodScannerScreen> createState() => _AiFoodScannerScreenState();
}

class _AiFoodScannerScreenState extends State<AiFoodScannerScreen> {
  final ImagePicker _picker = ImagePicker();
  String? _imagePath;
  bool _analyzing = false;
  bool _loggingItem = false;
  String? _error;
  ScannerAnalysisResult? _result;
  Meal _meal = fit.openMeal;

  Future<void> _pickAndAnalyze(ImageSource source) async {
    if (!nutri.isAuthenticated) {
      await showNutriAuthSheet(context);
      if (!nutri.isAuthenticated) return;
    }

    try {
      final XFile? file = await _picker.pickImage(
        source: source,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 82,
      );
      if (file == null) return;

      setState(() {
        _imagePath = file.path;
        _analyzing = true;
        _error = null;
        _result = null;
      });

      final bytes = await File(file.path).readAsBytes();
      final lower = file.path.toLowerCase();
      final mime = lower.endsWith('.png')
          ? 'image/png'
          : lower.endsWith('.webp')
              ? 'image/webp'
              : 'image/jpeg';

      final analysis = await nutri.api.analyzeFoodImage(
        imageBase64: base64Encode(bytes),
        mimeType: mime,
        mealTypeHint: NutriContractMappers.normalizeMealType(_meal.id),
      );
      if (mounted) {
        setState(() => _result = analysis);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Food recognition unavailable: $e');
      }
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  Future<void> _logItem(ScannedFoodItem item) async {
    if (_loggingItem) return;
    setState(() => _loggingItem = true);
    try {
      final note = await nutri.logScannedFood(item: item, meal: _meal);
      if (mounted) {
        showNotchToast(
          context,
          note ?? 'Logged "${item.foodName}" to ${fit.mealLabel(_meal)} & synced',
        );
      }
    } finally {
      if (mounted) setState(() => _loggingItem = false);
    }
  }

  Future<void> _editItem(ScannedFoodItem item) async {
    final nameCtrl = TextEditingController(text: item.foodName);
    final srvCtrl = TextEditingController(text: item.estimatedServingLabel);
    final kcalCtrl = TextEditingController(text: (item.calories ?? 0).round().toString());
    final proCtrl = TextEditingController(text: (item.proteinG ?? 0).toStringAsFixed(1));
    final carbsCtrl = TextEditingController(text: (item.carbsG ?? 0).toStringAsFixed(1));
    final fatCtrl = TextEditingController(text: (item.fatG ?? 0).toStringAsFixed(1));

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AppSheet(
        children: [
          Text(NsCopy.editScannedTitle,
              style: AppTheme.f(19, weight: FontWeight.w800, color: context.gc.text)),
          const SizedBox(height: 12),
          TextField(
            controller: nameCtrl,
            decoration: InputDecoration(labelText: 'Food Name', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: srvCtrl,
            decoration: InputDecoration(labelText: 'Serving Size', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: TextField(controller: kcalCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Calories'))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: proCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Protein g'))),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: TextField(controller: carbsCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Carbs g'))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: fatCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Fat g'))),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 46,
            child: FilledButton(
              onPressed: () {
                setState(() {
                  item.foodName = nameCtrl.text.trim().isEmpty ? item.foodName : nameCtrl.text.trim();
                  item.estimatedServingLabel = srvCtrl.text.trim();
                  item.calories = double.tryParse(kcalCtrl.text) ?? item.calories;
                  item.proteinG = double.tryParse(proCtrl.text) ?? item.proteinG;
                  item.carbsG = double.tryParse(carbsCtrl.text) ?? item.carbsG;
                  item.fatG = double.tryParse(fatCtrl.text) ?? item.fatG;
                });
                Navigator.of(context).pop();
              },
              child: const Text(NsCopy.applyEditsBtn),
            ),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    srvCtrl.dispose();
    kcalCtrl.dispose();
    proCtrl.dispose();
    carbsCtrl.dispose();
    fatCtrl.dispose();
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
            title: NsCopy.scannerTitle,
            onBack: fit.popRoute,
            actions: [
              IconButton(
                icon: Icon(
                  nutri.isAuthenticated ? PhosphorIconsFill.userCheck : PhosphorIconsRegular.signIn,
                  color: nutri.isAuthenticated ? gc.sage : gc.warn,
                ),
                onPressed: () => showNutriAuthSheet(context),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            NsCopy.scannerIntro,
            style: AppTheme.f(13, color: gc.textSecondary, height: 1.4),
          ),
          const SizedBox(height: 14),
          SoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_imagePath != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.file(
                      File(_imagePath!),
                      height: 180,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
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
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _analyzing ? null : () => _pickAndAnalyze(ImageSource.camera),
                        icon: const Icon(PhosphorIconsFill.camera),
                        label: const Text(NsCopy.cameraBtn),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _analyzing ? null : () => _pickAndAnalyze(ImageSource.gallery),
                        icon: const Icon(PhosphorIconsRegular.image),
                        label: const Text(NsCopy.galleryBtn),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_analyzing) ...[
            const SizedBox(height: 16),
            const Center(child: CircularProgressIndicator()),
            const SizedBox(height: 8),
            Text(NsCopy.scanningPhoto,
                textAlign: TextAlign.center, style: AppTheme.f(13, color: gc.textSecondary)),
          ],
          if (_error != null) ...[
            const SizedBox(height: 14),
            SoftCard(
              color: gc.danger.withValues(alpha: 0.12),
              borderColor: gc.danger.withValues(alpha: 0.4),
              child: Text(_error!, style: AppTheme.f(13, weight: FontWeight.w600, color: gc.danger)),
            ),
          ],
          if (_result != null) ...[
            const SizedBox(height: 16),
            SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_result!.dishSummary, style: AppTheme.f(16, weight: FontWeight.w800, color: gc.text)),
                  const SizedBox(height: 6),
                  Text(_result!.disclaimer, style: AppTheme.f(12, color: gc.warn)),
                  if (_result!.items.isEmpty) ...[
                    const SizedBox(height: 10),
                    Text(NsCopy.noItemsRecognized,
                        style: AppTheme.f(13, color: gc.textSecondary)),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            for (final item in _result!.items) ...[
              SoftCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(item.foodName,
                              style: AppTheme.f(15.5, weight: FontWeight.w700, color: gc.text)),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: (item.inCatalog ? gc.sage : gc.warn).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(100),
                          ),
                          child: Text(
                            item.inCatalog ? 'Catalog Match' : 'Visual Estimate',
                            style: AppTheme.f(10.5,
                                weight: FontWeight.w700,
                                color: item.inCatalog ? gc.sage : gc.warn),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${item.estimatedServingLabel}'
                      '${item.estimatedGrams != null ? ' (~${item.estimatedGrams!.round()}g)' : ''} • '
                      '${item.calories?.round() ?? '?'} kcal | '
                      'P ${item.proteinG?.toStringAsFixed(1) ?? '?'}g | '
                      'C ${item.carbsG?.toStringAsFixed(1) ?? '?'}g | '
                      'F ${item.fatG?.toStringAsFixed(1) ?? '?'}g',
                      style: AppTheme.f(12.5, color: gc.textSecondary),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _editItem(item),
                          icon: const Icon(PhosphorIconsRegular.pencilSimple, size: 15),
                          label: const Text(NsCopy.confirmEditBtn),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: _loggingItem ? null : () => _logItem(item),
                          icon: const Icon(PhosphorIconsFill.plusCircle, size: 15),
                          label: Text(_loggingItem ? 'Logging...' : NsCopy.addDiaryShort),
                        ),
                      ],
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
}
