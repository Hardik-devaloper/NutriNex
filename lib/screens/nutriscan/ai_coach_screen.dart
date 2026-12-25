import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../l10n/nutriscan_strings.dart';
import '../../state/fit_state.dart';
import '../../state/nutriscan_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui_kit.dart';
import 'auth_sheet.dart';

class AiCoachScreen extends StatefulWidget {
  const AiCoachScreen({super.key});

  @override
  State<AiCoachScreen> createState() => _AiCoachScreenState();
}

class _AiCoachScreenState extends State<AiCoachScreen> {
  final TextEditingController _ctrl = TextEditingController();
  final ScrollController _scroll = ScrollController();

  static const _starterPrompts = [
    'What should I eat today?',
    'Is my current intake suitable for my goal?',
    'How can I increase my protein?',
    'Suggest a healthy Indian breakfast',
    'What can I cook with my available ingredients?',
    'How many calories do I have remaining?',
    'Suggest a budget-friendly high-protein meal',
    'Explain my daily nutrition report',
  ];

  @override
  void initState() {
    super.initState();
    nutri.addListener(_onUpdate);
  }

  @override
  void dispose() {
    nutri.removeListener(_onUpdate);
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onUpdate() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _ctrl.text).trim();
    if (text.isEmpty) return;
    if (preset == null) _ctrl.clear();
    await nutri.sendCoachPrompt(text);
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final today = DateTime.now();
    final macros = fit.totalOn(today);
    final goal = fit.goalsFor(today).kcal;
    final left = goal - macros.kcal.round();

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: ScreenHeader(
              title: NsCopy.coachTitle,
              onBack: fit.popRoute,
              actions: [
                if (nutri.coachHistory.isNotEmpty)
                  IconButton(
                    onPressed: nutri.clearCoachHistory,
                    icon: Icon(PhosphorIconsRegular.trash, size: 19, color: gc.textSecondary),
                    tooltip: 'Clear chat',
                  ),
                IconButton(
                  onPressed: () => showNutriAuthSheet(context),
                  icon: Icon(
                    nutri.isAuthenticated ? PhosphorIconsFill.userCheck : PhosphorIconsRegular.signIn,
                    size: 20,
                    color: nutri.isAuthenticated ? gc.sage : gc.warn,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: SoftCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              radius: 16,
              color: gc.bgRaised2,
              child: Row(
                children: [
                  Icon(
                    nutri.isAuthenticated ? PhosphorIconsFill.shieldCheck : PhosphorIconsRegular.lock,
                    size: 16,
                    color: nutri.isAuthenticated ? gc.sage : gc.warn,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      nutri.isAuthenticated
                          ? 'Context live • $left kcal remaining today • Pantry: ${nutri.pantryItems.length}'
                          : 'Sign in required for personalized Gemini AI coaching',
                      style: AppTheme.f(12, weight: FontWeight.w600, color: gc.textSecondary),
                    ),
                  ),
                  if (!nutri.isAuthenticated)
                    TextButton(
                      onPressed: () => showNutriAuthSheet(context),
                      child: const Text(NsCopy.signInChip),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
              children: [
                if (nutri.coachHistory.isEmpty) ...[
                  SoftCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(PhosphorIconsFill.sparkle, color: gc.accent, size: 20),
                            const SizedBox(width: 8),
                            Text(NsCopy.askCoachHeading,
                                style: AppTheme.f(16, weight: FontWeight.w800, color: gc.text)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          NsCopy.coachIntro,
                          style: AppTheme.f(13, color: gc.textSecondary, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(NsCopy.suggestedQuestionsKicker, style: kickerStyle(gc)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final q in _starterPrompts)
                        ActionChip(
                          label: Text(q, style: AppTheme.f(12.5, color: gc.text)),
                          onPressed: nutri.isCoachBusy ? null : () => _send(q),
                        ),
                    ],
                  ),
                ],
                for (final msg in nutri.coachHistory) _bubble(gc, msg),
                if (nutri.isCoachBusy)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                        const SizedBox(width: 10),
                        Text(NsCopy.coachAnalyzing,
                            style: AppTheme.f(12.5, color: gc.textSecondary)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (nutri.coachHistory.isNotEmpty)
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: _starterPrompts.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) => ActionChip(
                  label: Text(_starterPrompts[i], style: AppTheme.f(11.5, color: gc.textSecondary)),
                  onPressed: nutri.isCoachBusy ? null : () => _send(_starterPrompts[i]),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              104 + MediaQuery.paddingOf(context).bottom,
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    onSubmitted: (_) => _send(),
                    style: AppTheme.f(14.5, color: gc.text),
                    decoration: InputDecoration(
                      hintText: NsCopy.coachHint,
                      filled: true,
                      fillColor: gc.bgRaised,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide(color: gc.border),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: nutri.isCoachBusy ? null : () => _send(),
                  icon: const Icon(PhosphorIconsFill.paperPlaneRight),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bubble(GymColors gc, dynamic msg) {
    final isUser = msg.role == 'user';
    final bg = msg.isError
        ? gc.danger.withValues(alpha: 0.14)
        : (isUser ? gc.accentSoft : gc.bgRaised);
    final border = msg.isError ? gc.danger.withValues(alpha: 0.45) : gc.border;

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(14),
        constraints: const BoxConstraints(maxWidth: 420),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              msg.content,
              style: AppTheme.f(
                13.5,
                color: msg.isError ? gc.danger : gc.text,
                height: 1.45,
              ),
            ),
            if (msg.model != null) ...[
              const SizedBox(height: 6),
              Text(
                'Model: ${msg.model}',
                style: AppTheme.f(10.5, weight: FontWeight.w600, color: gc.textTertiary),
              ),
            ],
            if (!isUser && msg.suggestedFollowups.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final f in msg.suggestedFollowups)
                    ActionChip(
                      label: Text(f, style: AppTheme.f(11.5, color: gc.accent)),
                      onPressed: nutri.isCoachBusy ? null : () => _send(f),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
