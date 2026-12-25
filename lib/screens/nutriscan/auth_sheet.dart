import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../l10n/nutriscan_strings.dart';
import '../../services/auth_storage.dart';
import '../../state/nutriscan_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/liquid_notch.dart';
import '../../widgets/ui_kit.dart';

Future<void> showNutriAuthSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _NutriAuthSheet(),
  );
}

class _NutriAuthSheet extends StatefulWidget {
  const _NutriAuthSheet();

  @override
  State<_NutriAuthSheet> createState() => _NutriAuthSheetState();
}

class _NutriAuthSheetState extends State<_NutriAuthSheet> {
  bool _registerMode = false;
  bool _busy = false;
  String? _error;
  bool? _pingResult;
  bool _showServer = false;

  late final TextEditingController _email =
      TextEditingController(text: nutri.user?.email ?? '');
  final TextEditingController _password = TextEditingController();
  late final TextEditingController _name =
      TextEditingController(text: nutri.user?.fullName ?? '');
  late final TextEditingController _server =
      TextEditingController(text: nutri.serverUrl);

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    _server.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    final pass = _password.text;
    final name = _name.text.trim();

    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    if (pass.length < 8) {
      setState(() => _error = 'Password must be at least 8 characters.');
      return;
    }
    if (_registerMode && name.isEmpty) {
      setState(() => _error = 'Enter your full name.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_registerMode) {
        await nutri.register(email: email, password: pass, fullName: name);
      } else {
        await nutri.login(email: email, password: pass);
      }
      if (mounted) {
        Navigator.of(context).pop();
        showNotchToast(context, _registerMode ? 'Account created & signed in' : 'Signed in to NutriScan AI');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _testServer() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await nutri.updateServerUrl(_server.text);
      if (mounted) {
        _server.text = nutri.serverUrl;
        setState(() {
          _pingResult = nutri.serverReachable;
          _busy = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _pingResult = false;
          _busy = false;
        });
      }
    }
  }

  Future<void> _changePasswordDialog() async {
    final currentCtrl = TextEditingController();
    final nextCtrl = TextEditingController();
    String? err;
    var saving = false;

    await showDialog<void>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (dlgCtx, setDlg) => AlertDialog(
          title: const Text(NsCopy.changePassword),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: currentCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Current password'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nextCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New password (8+ chars)'),
              ),
              if (err != null) ...[
                const SizedBox(height: 10),
                Text(err!, style: TextStyle(color: dlgCtx.gc.danger, fontSize: 12)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(dlgCtx).pop(),
              child: const Text(NsCopy.cancelBtn),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (nextCtrl.text.length < 8) {
                        setDlg(() => err = 'New password must be at least 8 characters.');
                        return;
                      }
                      setDlg(() {
                        saving = true;
                        err = null;
                      });
                      try {
                        await nutri.changePassword(
                          currentPassword: currentCtrl.text,
                          newPassword: nextCtrl.text,
                        );
                        if (dlgCtx.mounted) Navigator.of(dlgCtx).pop();
                        if (mounted) {
                          showNotchToast(context, 'Password updated. Please sign in again.');
                        }
                      } catch (e) {
                        setDlg(() {
                          saving = false;
                          err = e.toString();
                        });
                      }
                    },
              child: const Text(NsCopy.updateBtn),
            ),
          ],
        ),
      ),
    );
    currentCtrl.dispose();
    nextCtrl.dispose();
  }

  Future<void> _deleteAccountDialog() async {
    final passCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? err;
    var deleting = false;

    await showDialog<void>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (dlgCtx, setDlg) => AlertDialog(
          title: const Text(NsCopy.deleteAccount),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(NsCopy.deleteAccountConfirmBody),
              const SizedBox(height: 12),
              TextField(
                controller: confirmCtrl,
                decoration: const InputDecoration(labelText: 'Type DELETE to confirm'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: passCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Password'),
              ),
              if (err != null) ...[
                const SizedBox(height: 10),
                Text(err!, style: TextStyle(color: dlgCtx.gc.danger, fontSize: 12)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: deleting ? null : () => Navigator.of(dlgCtx).pop(),
              child: const Text(NsCopy.cancelBtn),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: dlgCtx.gc.danger),
              onPressed: deleting
                  ? null
                  : () async {
                      if (confirmCtrl.text.trim() != 'DELETE') {
                        setDlg(() => err = 'Type DELETE in uppercase to confirm.');
                        return;
                      }
                      setDlg(() {
                        deleting = true;
                        err = null;
                      });
                      try {
                        await nutri.deleteAccount(
                          password: passCtrl.text,
                          confirmation: confirmCtrl.text.trim(),
                        );
                        if (dlgCtx.mounted) Navigator.of(dlgCtx).pop();
                        if (mounted) {
                          Navigator.of(context).pop();
                          showNotchToast(context, 'Account permanently deleted');
                        }
                      } catch (e) {
                        setDlg(() {
                          deleting = false;
                          err = e.toString();
                        });
                      }
                    },
              child: const Text(NsCopy.deleteAccount),
            ),
          ],
        ),
      ),
    );
    passCtrl.dispose();
    confirmCtrl.dispose();
  }

  Future<void> _sessionsDialog() async {
    setState(() => _busy = true);
    try {
      var sessions = await nutri.listSessions();
      if (!mounted) return;
      setState(() => _busy = false);
      await showDialog<void>(
        context: context,
        builder: (dlgCtx) => StatefulBuilder(
          builder: (dlgCtx, setDlg) => AlertDialog(
            title: const Text(NsCopy.activeSessions),
            content: SizedBox(
              width: 340,
              child: sessions.isEmpty
                  ? const Text(NsCopy.noActiveSessions)
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: sessions.length,
                      separatorBuilder: (_, _) => const Divider(height: 12),
                      itemBuilder: (_, i) {
                        final s = sessions[i];
                        return Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${s.deviceName ?? s.devicePlatform ?? 'Device'}${s.isCurrent ? ' (This device)' : ''}',
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                  ),
                                  Text(
                                    'Platform: ${s.devicePlatform ?? 'unknown'}',
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              onPressed: () async {
                                await nutri.revokeSession(s.id);
                                if (!nutri.isAuthenticated) {
                                  if (dlgCtx.mounted) Navigator.of(dlgCtx).pop();
                                  return;
                                }
                                sessions = await nutri.listSessions();
                                if (dlgCtx.mounted) setDlg(() {});
                              },
                              child: const Text(NsCopy.revokeBtn),
                            ),
                          ],
                        );
                      },
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dlgCtx).pop(),
                child: const Text(NsCopy.closeBtn),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final signedIn = nutri.isAuthenticated;

    return AppSheet(
      children: [
        Row(
          children: [
            Icon(PhosphorIconsFill.sparkle, color: gc.accent, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                signedIn ? NsCopy.cloudSessionTitle : NsCopy.accountTitle,
                style: AppTheme.f(20, weight: FontWeight.w800, color: gc.text),
              ),
            ),
            IconButton(
              onPressed: () => setState(() => _showServer = !_showServer),
              icon: Icon(
                PhosphorIconsRegular.slidersHorizontal,
                color: gc.textSecondary,
                size: 20,
              ),
              tooltip: 'Backend server URL',
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          NsCopy.tokenSecurityHint,
          style: AppTheme.f(12, weight: FontWeight.w500, color: gc.textSecondary),
        ),
        if (_showServer) ...[
          const SizedBox(height: 14),
          SoftCard(
            padding: const EdgeInsets.all(14),
            color: gc.bgRaised2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(NsCopy.backendUrlKicker, style: kickerStyle(gc)),
                const SizedBox(height: 8),
                TextField(
                  controller: _server,
                  style: AppTheme.f(13.5, color: gc.text),
                  decoration: InputDecoration(
                    hintText: AuthStorage.defaultServerUrl,
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _pingResult == null
                            ? 'Default: ${AuthStorage.defaultServerUrl}'
                            : (_pingResult!
                                ? 'Connected to NutriScan backend'
                                : 'Backend unreachable'),
                        style: AppTheme.f(
                          12,
                          weight: FontWeight.w600,
                          color: _pingResult == true ? gc.sage : gc.textSecondary,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _testServer,
                      child: const Text(NsCopy.saveAndTest),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (signedIn) ...[
          SoftCard(
            color: gc.bgRaised2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(nutri.user?.fullName ?? 'Signed in',
                    style: AppTheme.f(17, weight: FontWeight.w800, color: gc.text)),
                const SizedBox(height: 4),
                Text(nutri.user?.email ?? '',
                    style: AppTheme.f(13, color: gc.textSecondary)),
                const SizedBox(height: 10),
                Text(
                  nutri.isSyncing
                      ? NsCopy.syncInProgress
                      : nutri.hasPermanentSyncFailures
                          ? '${NsCopy.syncStatusFailed} (${nutri.permanentFailureCount})'
                          : nutri.pendingSyncCount > 0
                              ? '${NsCopy.syncStatusPending} (${nutri.pendingSyncCount})'
                              : nutri.serverReachable == true
                                  ? '${NsCopy.syncStatusSynced} (${nutri.serverUrl})'
                                  : NsCopy.syncStatusOffline,
                  style: AppTheme.f(
                    12,
                    weight: FontWeight.w600,
                    color: nutri.hasPermanentSyncFailures
                        ? gc.danger
                        : (nutri.serverReachable == true && nutri.pendingSyncCount == 0)
                            ? gc.sage
                            : gc.warn,
                  ),
                ),
                if (nutri.syncErrorMessage != null && nutri.pendingSyncCount > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    nutri.syncErrorMessage!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.f(11, color: gc.textSecondary),
                  ),
                ],
                if (nutri.hasPermanentSyncFailures) ...[
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: _busy ? null : () async => nutri.discardPermanentFailures(),
                      style: TextButton.styleFrom(
                        foregroundColor: gc.danger,
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 32),
                      ),
                      child: const Text(NsCopy.discardFailedBtn),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (nutri.hasMigratableGuestData) ...[
            const SizedBox(height: 12),
            SoftCard(
              color: gc.accentSoft,
              borderColor: gc.accent.withValues(alpha: 0.35),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    NsCopy.importGuestTitle,
                    style: AppTheme.f(14, weight: FontWeight.w800, color: gc.text),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    NsCopy.importGuestSubtitle,
                    style: AppTheme.f(12, color: gc.textSecondary, height: 1.35),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () async {
                            final nav = Navigator.of(context);
                            setState(() => _busy = true);
                            final count = await nutri.migrateGuestDataToCurrentAccount();
                            if (!mounted) return;
                            setState(() => _busy = false);
                            if (nav.mounted) {
                              showNotchToast(nav.context, 'Imported $count guest record(s)');
                            }
                          },
                    child: const Text(NsCopy.importGuestBtn),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          final nav = Navigator.of(context);
                          setState(() => _busy = true);
                          final res = await nutri.syncNow(pullUpdates: true, resetRetry: true);
                          await nutri.refreshAuthenticatedData();
                          if (!mounted) return;
                          setState(() => _busy = false);
                          if (nav.mounted) {
                            showNotchToast(
                              nav.context,
                              res.ok
                                  ? 'Synced profile & cloud data'
                                  : (res.errorMessage ?? 'Pending offline sync (${nutri.pendingSyncCount})'),
                            );
                          }
                        },
                  child: Text(nutri.pendingSyncCount > 0 ? NsCopy.retrySyncBtn : NsCopy.refreshSync),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: gc.danger),
                  onPressed: _busy
                      ? null
                      : () async {
                          final nav = Navigator.of(context);
                          await nutri.logout();
                          if (mounted && nav.mounted) nav.pop();
                        },
                  child: const Text(NsCopy.signOut),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              TextButton(
                onPressed: _busy ? null : _sessionsDialog,
                child: const Text(NsCopy.activeSessions),
              ),
              TextButton(
                onPressed: _busy ? null : _changePasswordDialog,
                child: const Text(NsCopy.changePassword),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () async {
                        final nav = Navigator.of(context);
                        await nutri.logout(allDevices: true);
                        if (mounted && nav.mounted) nav.pop();
                      },
                child: const Text(NsCopy.signOutAll),
              ),
              TextButton(
                onPressed: _busy ? null : _deleteAccountDialog,
                style: TextButton.styleFrom(foregroundColor: gc.danger),
                child: const Text(NsCopy.deleteAccount),
              ),
            ],
          ),
        ] else ...[
          Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  label: const Center(child: Text(NsCopy.signInChip)),
                  selected: !_registerMode,
                  onSelected: (_) => setState(() {
                    _registerMode = false;
                    _error = null;
                  }),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ChoiceChip(
                  label: const Center(child: Text(NsCopy.createAccount)),
                  selected: _registerMode,
                  onSelected: (_) => setState(() {
                    _registerMode = true;
                    _error = null;
                  }),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_registerMode) ...[
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              style: AppTheme.f(14.5, color: gc.text),
              decoration: InputDecoration(
                labelText: 'Full Name',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            style: AppTheme.f(14.5, color: gc.text),
            decoration: InputDecoration(
              labelText: 'Email',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            obscureText: true,
            style: AppTheme.f(14.5, color: gc.text),
            decoration: InputDecoration(
              labelText: 'Password (8+ chars)',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            SoftCard(
              padding: const EdgeInsets.all(12),
              color: gc.danger.withValues(alpha: 0.12),
              borderColor: gc.danger.withValues(alpha: 0.45),
              child: Text(
                _error!,
                style: AppTheme.f(12.5, weight: FontWeight.w600, color: gc.danger),
              ),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            height: 48,
            child: FilledButton.icon(
              onPressed: _busy ? null : _submit,
              icon: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(_registerMode ? PhosphorIconsFill.userPlus : PhosphorIconsFill.signIn),
              label: Text(_registerMode ? NsCopy.createNutriScanBtn : NsCopy.signInChip),
            ),
          ),
        ],
      ],
    );
  }
}
