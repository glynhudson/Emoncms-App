import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';

enum _UpgradeMethod { credentials, writeApiKey }

/// Ensures the active Emoncms account has a Read-Write API key before modifying
/// server data (such as saving, renaming, or deleting graphs).
///
/// If the account only has a Read-Only API key, prompts the user to either sign
/// in with their Emoncms username & password (to fetch the Read-Write API key
/// automatically without storing the password) or paste their Read-Write key.
/// Returns `true` when write access is available.
Future<bool> ensureWriteAccess(
  BuildContext context,
  AppState appState, {
  String actionDescription = 'save, rename, or delete graphs',
}) async {
  final account = appState.activeAccount;
  if (account == null || !account.isConfigured) return false;
  if (account.canWrite) return true;

  final upgraded = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _WriteAccessSheet(
      appState: appState,
      actionDescription: actionDescription,
    ),
  );

  return upgraded == true && (appState.activeAccount?.canWrite ?? false);
}

class _WriteAccessSheet extends StatefulWidget {
  const _WriteAccessSheet({
    required this.appState,
    required this.actionDescription,
  });

  final AppState appState;
  final String actionDescription;

  @override
  State<_WriteAccessSheet> createState() => _WriteAccessSheetState();
}

class _WriteAccessSheetState extends State<_WriteAccessSheet> {
  _UpgradeMethod _method = _UpgradeMethod.credentials;
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _writeKeyCtrl = TextEditingController();
  bool _obscurePassword = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _writeKeyCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitCredentials() async {
    final account = widget.appState.activeAccount;
    if (account == null) return;
    final username = _usernameCtrl.text.trim();
    final password = _passwordCtrl.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() => _error = 'Enter your Emoncms username and password.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final auth = await widget.appState.api.authenticate(
        host: account.normalizedHost,
        useSsl: account.useSsl,
        username: username,
        password: password,
      );
      final writeKey = auth.writeApiKey?.trim() ?? '';
      if (writeKey.isEmpty) {
        throw Exception('This Emoncms user does not have a Read-Write API key.');
      }
      await widget.appState.saveAccount(
        account.copyWith(
          apiKey: auth.readApiKey.isNotEmpty ? auth.readApiKey : account.apiKey,
          writeApiKey: writeKey,
          gravatarHash: auth.gravatarHash ?? account.gravatarHash,
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitWriteKey() async {
    final account = widget.appState.activeAccount;
    if (account == null) return;
    final key = _writeKeyCtrl.text.trim();
    if (key.isEmpty) {
      setState(() => _error = 'Paste your Read-Write API key.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      // Verify the key works against the configured server.
      await widget.appState.api.fetchFeeds(account.copyWith(apiKey: key));
      await widget.appState.saveAccount(account.copyWith(writeApiKey: key));
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not verify API key: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.appState.activeAccount;
    final isCreds = _method == _UpgradeMethod.credentials;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.lock_open_rounded, color: Color(0xFF3399FF)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Write Access Required',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: _busy ? null : () => Navigator.of(context).pop(false),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'To ${widget.actionDescription} on ${account?.normalizedHost ?? 'Emoncms'}, '
              'sign in with your Emoncms password or provide a Read-Write API key.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 16),
            SegmentedButton<_UpgradeMethod>(
              segments: const [
                ButtonSegment(
                  value: _UpgradeMethod.credentials,
                  icon: Icon(Icons.person_outline),
                  label: Text('Password Login'),
                ),
                ButtonSegment(
                  value: _UpgradeMethod.writeApiKey,
                  icon: Icon(Icons.key_outlined),
                  label: Text('RW API Key'),
                ),
              ],
              selected: {_method},
              onSelectionChanged: (sel) {
                setState(() {
                  _method = sel.first;
                  _error = null;
                });
              },
            ),
            const SizedBox(height: 16),
            if (isCreds) ...[
              TextField(
                controller: _usernameCtrl,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.username],
                decoration: const InputDecoration(
                  labelText: 'Emoncms Username',
                  prefixIcon: Icon(Icons.person_outline),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _passwordCtrl,
                obscureText: _obscurePassword,
                autofillHints: const [AutofillHints.password],
                onSubmitted: (_) => _busy ? null : _submitCredentials(),
                decoration: InputDecoration(
                  labelText: 'Password',
                  helperText: 'Used once to fetch your Read-Write API key (not stored)',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    icon: Icon(_obscurePassword ? Icons.visibility : Icons.visibility_off),
                    onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _busy ? null : _submitCredentials,
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.login),
                label: const Text('Sign In & Enable Write Access'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ] else ...[
              TextField(
                controller: _writeKeyCtrl,
                onSubmitted: (_) => _busy ? null : _submitWriteKey(),
                decoration: const InputDecoration(
                  labelText: 'Read-Write API Key',
                  hintText: '32-character Read & Write API key',
                  helperText: 'Found under Emoncms → Setup → My Account',
                  prefixIcon: Icon(Icons.vpn_key_outlined),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _busy ? null : _submitWriteKey,
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check),
                label: const Text('Save Read-Write Key'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.redAccent),
                ),
                child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
