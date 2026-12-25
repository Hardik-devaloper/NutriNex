import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../l10n/nutriscan_strings.dart';
import '../../state/fit_state.dart';
import '../../state/nutriscan_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/liquid_notch.dart';
import '../../widgets/ui_kit.dart';

class PantryGroceryScreen extends StatefulWidget {
  const PantryGroceryScreen({super.key});

  @override
  State<PantryGroceryScreen> createState() => _PantryGroceryScreenState();
}

class _PantryGroceryScreenState extends State<PantryGroceryScreen> {
  int _tab = 0; // 0 = Pantry, 1 = Grocery List

  @override
  void initState() {
    super.initState();
    nutri.addListener(_onUpdate);
  }

  @override
  void dispose() {
    nutri.removeListener(_onUpdate);
    super.dispose();
  }

  void _onUpdate() {
    if (mounted) setState(() {});
  }

  Future<void> _showAddPantryDialog() async {
    final nameCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '250');
    final unitCtrl = TextEditingController(text: 'g');
    final lowCtrl = TextEditingController(text: '100');
    DateTime? expiry = DateTime.now().add(const Duration(days: 7));

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setModal) => AppSheet(
          children: [
            Text(NsCopy.addPantryTitle,
                style: AppTheme.f(19, weight: FontWeight.w800, color: ctx.gc.text)),
            const SizedBox(height: 12),
            TextField(
              controller: nameCtrl,
              decoration: InputDecoration(
                labelText: 'Ingredient Name (e.g. Moong Dal, Paneer)',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: qtyCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Quantity',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: unitCtrl,
                    decoration: InputDecoration(
                      labelText: 'Unit (g, ml, pcs)',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: lowCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Low-stock alert threshold',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 10),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(NsCopy.expiryDateTitle),
              subtitle: Text(expiry == null ? 'No expiry set' : DateFormat.yMMMd().format(expiry!)),
              trailing: TextButton(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: ctx,
                    initialDate: expiry ?? DateTime.now().add(const Duration(days: 7)),
                    firstDate: DateTime.now().subtract(const Duration(days: 1)),
                    lastDate: DateTime.now().add(const Duration(days: 730)),
                  );
                  if (picked != null) setModal(() => expiry = picked);
                },
                child: const Text(NsCopy.pickDateBtn),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 46,
              child: FilledButton(
                onPressed: () async {
                  if (nameCtrl.text.trim().isEmpty) return;
                  await nutri.addPantryItem(
                    name: nameCtrl.text,
                    quantity: double.tryParse(qtyCtrl.text) ?? 1,
                    unit: unitCtrl.text,
                    expiryDate: expiry,
                    lowStockThreshold: double.tryParse(lowCtrl.text) ?? 1,
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text(NsCopy.saveToPantryBtn),
              ),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    qtyCtrl.dispose();
    unitCtrl.dispose();
    lowCtrl.dispose();
  }

  Future<void> _showAddGroceryDialog() async {
    final nameCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    final unitCtrl = TextEditingController(text: 'pack');
    final costCtrl = TextEditingController(text: '60');

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AppSheet(
        children: [
          Text(NsCopy.addGroceryTitle,
              style: AppTheme.f(19, weight: FontWeight.w800, color: context.gc.text)),
          const SizedBox(height: 12),
          TextField(
            controller: nameCtrl,
            decoration: InputDecoration(
              labelText: 'Item Name',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: qtyCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: 'Qty', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: unitCtrl,
                  decoration: InputDecoration(labelText: 'Unit', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: costCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: 'Est INR', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 46,
            child: FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                await nutri.addGroceryItem(
                  name: nameCtrl.text,
                  quantity: double.tryParse(qtyCtrl.text) ?? 1,
                  unit: unitCtrl.text,
                  estimatedCostInr: double.tryParse(costCtrl.text),
                  sourceLabel: 'Manual',
                );
                if (mounted) Navigator.of(context).pop();
              },
              child: const Text(NsCopy.addToGroceryBtn),
            ),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    qtyCtrl.dispose();
    unitCtrl.dispose();
    costCtrl.dispose();
  }

  Future<void> _showBudgetDialog() async {
    final ctrl = TextEditingController(text: nutri.groceryBudgetInr.round().toString());
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AppSheet(
        children: [
          Text(NsCopy.groceryBudgetTitle,
              style: AppTheme.f(19, weight: FontWeight.w800, color: ctx.gc.text)),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Weekly Budget in INR',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 46,
            child: FilledButton(
              onPressed: () async {
                final val = double.tryParse(ctrl.text.trim());
                if (val == null || val <= 0) return;
                await nutri.setGroceryBudget(val);
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text(NsCopy.saveBudgetBtn),
            ),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _importFromMealPlans() async {
    var added = 0;
    for (final plan in fit.activeMealPlans) {
      for (final entry in plan.items) {
        await nutri.addGroceryItem(
          name: entry.name,
          quantity: entry.totalGrams > 0 ? entry.totalGrams : 1,
          unit: entry.totalGrams > 0 ? 'g' : 'serving',
          sourceLabel: plan.name,
        );
        added++;
      }
    }
    if (mounted) {
      showNotchToast(
        context,
        added > 0
            ? 'Imported $added items from active Meal Plans'
            : 'No planned meals found — create a meal plan in Nutrition first',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final expiring = nutri.expiringSoonPantry;
    final lowStock = nutri.lowStockPantry;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 120),
        children: [
          ScreenHeader(
            title: NsCopy.pantryGroceryTitle,
            onBack: fit.popRoute,
            actions: [
              IconButton(
                onPressed: _tab == 0 ? _showAddPantryDialog : _showAddGroceryDialog,
                icon: const Icon(PhosphorIconsBold.plusCircle),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (nutri.isAuthenticated &&
              (nutri.pendingSyncCount > 0 ||
                  nutri.hasPermanentSyncFailures ||
                  nutri.serverReachable == false)) ...[
            SoftCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              color: gc.warn.withValues(alpha: 0.10),
              borderColor: gc.warn.withValues(alpha: 0.35),
              child: Row(
                children: [
                  Icon(PhosphorIconsRegular.cloudSlash, size: 17, color: gc.warn),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      nutri.pendingSyncCount > 0
                          ? '${NsCopy.syncStatusPending} (${nutri.pendingSyncCount})'
                          : NsCopy.syncStatusOffline,
                      style: AppTheme.f(12, weight: FontWeight.w600, color: gc.text),
                    ),
                  ),
                  TextButton(
                    onPressed: nutri.isSyncing
                        ? null
                        : () => nutri.syncNow(pullUpdates: true, resetRetry: true),
                    child: const Text(NsCopy.retrySyncBtn),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  label: Center(child: Text('Pantry (${nutri.pantryItems.length})')),
                  selected: _tab == 0,
                  onSelected: (_) => setState(() => _tab = 0),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ChoiceChip(
                  label: Center(child: Text('Grocery (${nutri.groceryItems.length})')),
                  selected: _tab == 1,
                  onSelected: (_) => setState(() => _tab = 1),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_tab == 0) ...[
            if (expiring.isNotEmpty || lowStock.isNotEmpty) ...[
              SoftCard(
                color: gc.warn.withValues(alpha: 0.12),
                borderColor: gc.warn.withValues(alpha: 0.45),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(PhosphorIconsFill.warningCircle, color: gc.warn, size: 18),
                        const SizedBox(width: 8),
                        Text(NsCopy.alertsTitle,
                            style: AppTheme.f(14, weight: FontWeight.w800, color: gc.warn)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (expiring.isNotEmpty)
                      Text(
                        'Expiring soon: ${expiring.map((e) => e.name).join(', ')}',
                        style: AppTheme.f(12.5, color: gc.text),
                      ),
                    if (lowStock.isNotEmpty)
                      Text(
                        'Low stock: ${lowStock.map((e) => e.name).join(', ')}',
                        style: AppTheme.f(12.5, color: gc.textSecondary),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () {
                    fit.pushRoute('ai-recipe');
                  },
                  icon: const Icon(PhosphorIconsFill.sparkle, size: 17),
                  label: const Text(NsCopy.suggestPantryBtn),
                ),
                OutlinedButton.icon(
                  onPressed: _showAddPantryDialog,
                  icon: const Icon(PhosphorIconsRegular.plus, size: 17),
                  label: const Text(NsCopy.addIngredientBtn),
                ),
                if (nutri.pantryItems.isEmpty)
                  OutlinedButton(
                    onPressed: nutri.loadIndianStarterPantry,
                    child: const Text(NsCopy.loadStartersBtn),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (nutri.pantryItems.isEmpty)
              SoftCard(
                child: Text(
                  NsCopy.pantryEmptyMsg,
                  style: AppTheme.f(13, color: gc.textSecondary, height: 1.4),
                ),
              ),
            for (final item in nutri.pantryItems) ...[
              SoftCard(
                padding: const EdgeInsets.all(14),
                borderColor: item.isExpiringSoon ? gc.warn.withValues(alpha: 0.5) : null,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.name, style: AppTheme.f(15, weight: FontWeight.w700, color: gc.text)),
                          const SizedBox(height: 3),
                          Text(
                            '${item.quantity.toStringAsFixed(item.quantity == item.quantity.roundToDouble() ? 0 : 1)} ${item.unit}'
                            '${item.expiryDate != null ? ' • Exp ${DateFormat.MMMd().format(item.expiryDate!)}' : ''}',
                            style: AppTheme.f(
                              12,
                              color: item.isExpiringSoon ? gc.warn : gc.textSecondary,
                            ),
                          ),
                          if (item.isLowStock || item.isExpiringSoon)
                            Text(
                              [
                                if (item.isExpiringSoon) 'Use soon',
                                if (item.isLowStock) 'Low stock',
                              ].join(' • '),
                              style: AppTheme.f(11, weight: FontWeight.w700, color: gc.warn),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => nutri.adjustPantryQuantity(item.id, item.unit == 'g' ? -50 : -1),
                      icon: const Icon(PhosphorIconsRegular.minusCircle, size: 20),
                    ),
                    IconButton(
                      onPressed: () => nutri.adjustPantryQuantity(item.id, item.unit == 'g' ? 50 : 1),
                      icon: const Icon(PhosphorIconsRegular.plusCircle, size: 20),
                    ),
                    IconButton(
                      onPressed: () => nutri.removePantryItem(item.id),
                      icon: Icon(PhosphorIconsRegular.trash, size: 18, color: gc.textTertiary),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ] else ...[
            if (nutri.pendingSyncCount > 0 || (nutri.lastError != null && nutri.isAuthenticated)) ...[
              SoftCard(
                color: gc.warn.withValues(alpha: 0.12),
                borderColor: gc.warn.withValues(alpha: 0.4),
                child: Row(
                  children: [
                    Icon(PhosphorIconsRegular.cloudSlash, size: 16, color: gc.warn),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        nutri.pendingSyncCount > 0
                            ? 'Pending sync (${nutri.pendingSyncCount}) — changes preserved locally'
                            : 'Sync issue: ${nutri.lastError}',
                        style: AppTheme.f(12, weight: FontWeight.w600, color: gc.warn),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            SoftCard(
              color: gc.bgRaised2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      GestureDetector(
                        onTap: _showBudgetDialog,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(NsCopy.budgetTargetKicker, style: kickerStyle(gc)),
                                const SizedBox(width: 4),
                                Icon(PhosphorIconsRegular.pencilSimple, size: 12, color: gc.textSecondary),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'INR ${nutri.groceryBudgetInr.round()}',
                              style: AppTheme.d(20, weight: FontWeight.w800, color: gc.text),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(NsCopy.estimatedCartKicker, style: kickerStyle(gc)),
                          const SizedBox(height: 4),
                          Text(
                            'INR ${(nutri.serverKitchenSettings?.totalEstimatedCostInr ?? nutri.estimatedGroceryTotalInr).round()}',
                            style: AppTheme.d(
                              20,
                              weight: FontWeight.w800,
                              color: nutri.remainingGroceryBudgetInr >= 0 ? gc.sage : gc.danger,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Remaining: INR ${nutri.remainingGroceryBudgetInr.round()}'
                    '${nutri.serverKitchenSettings != null ? ' • Purchased: INR ${nutri.serverKitchenSettings!.purchasedCostInr.round()}' : ''}',
                    style: AppTheme.f(11.5, color: gc.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _showAddGroceryDialog,
                  icon: const Icon(PhosphorIconsRegular.plus, size: 17),
                  label: const Text(NsCopy.addGroceryItemBtn),
                ),
                OutlinedButton.icon(
                  onPressed: _importFromMealPlans,
                  icon: const Icon(PhosphorIconsRegular.calendarCheck, size: 17),
                  label: const Text(NsCopy.fromMealPlansBtn),
                ),
                if (nutri.groceryItems.any((g) => g.purchased))
                  OutlinedButton(
                    onPressed: nutri.clearPurchasedGroceries,
                    child: const Text(NsCopy.clearPurchasedBtn),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (nutri.groceryItems.isEmpty)
              SoftCard(
                child: Text(
                  NsCopy.groceryEmptyMsg,
                  style: AppTheme.f(13, color: gc.textSecondary, height: 1.4),
                ),
              ),
            for (final g in nutri.groceryItems) ...[
              SoftCard(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    Checkbox(
                      value: g.purchased,
                      onChanged: (_) => nutri.toggleGroceryPurchased(g.id),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${g.name} (${g.quantity.toStringAsFixed(g.quantity == g.quantity.roundToDouble() ? 0 : 1)} ${g.unit})',
                            style: AppTheme.f(
                              14.5,
                              weight: FontWeight.w600,
                              color: g.purchased ? gc.textTertiary : gc.text,
                            ).copyWith(
                              decoration: g.purchased ? TextDecoration.lineThrough : null,
                            ),
                          ),
                          if (g.sourceLabel != null || g.estimatedCostInr != null)
                            Text(
                              [
                                if (g.sourceLabel != null) g.sourceLabel!,
                                if (g.estimatedCostInr != null) 'Est INR ${g.estimatedCostInr!.round()}',
                              ].join(' • '),
                              style: AppTheme.f(11.5, color: gc.textSecondary),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => nutri.removeGroceryItem(g.id),
                      icon: Icon(PhosphorIconsRegular.trash, size: 18, color: gc.textTertiary),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
            ],
          ],
        ],
      ),
    );
  }
}
