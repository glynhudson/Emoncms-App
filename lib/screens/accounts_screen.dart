import 'package:material_ui/material_ui.dart';

import '../models/emoncms_account.dart';
import '../services/app_state.dart';
import '../services/emoncms_api.dart';
import '../utils/gravatar.dart';
import '../widgets/account_avatar.dart';
import 'qr_scanner_screen.dart';

class AccountsScreen extends StatelessWidget {
  const AccountsScreen({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final accounts = appState.accounts;
    final activeId = appState.activeAccount?.id;

    return Scaffold(
      body: accounts.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.bolt_rounded,
                      size: 64,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Welcome to Emoncms',
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Sign in with your Emoncms username & password, or connect with an API key or QR code.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: () => _openEditor(context, null),
                      icon: const Icon(Icons.login),
                      label: const Text('Sign In / Add Account'),
                    ),
                  ],
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
              itemCount: accounts.length,
              itemBuilder: (context, index) {
                final account = accounts[index];
                final isActive = account.id == activeId;
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: isActive
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.4),
                      width: isActive ? 1.5 : 1,
                    ),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    leading: AccountAvatar(
                      account: account,
                      size: 42,
                      isActive: isActive,
                      showGravatar: appState.gravatarEnabled,
                    ),
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(
                            account.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (isActive)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'Active',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                          ),
                      ],
                    ),
                    subtitle: Text(
                      '${account.baseUrl}\n'
                      '${account.canWrite ? 'Read & Write enabled' : 'Read-only'} • '
                      'Key: ${account.apiKey.isEmpty ? '(not set)' : '••••${account.apiKey.substring(account.apiKey.length > 4 ? account.apiKey.length - 4 : 0)}'}',
                    ),
                    isThreeLine: true,
                    onTap: () async {
                      await appState.selectAccount(account.id);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Switched to ${account.name}')),
                        );
                      }
                    },
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit_outlined),
                          tooltip: 'Edit account',
                          onPressed: () => _openEditor(context, account),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          tooltip: 'Delete account',
                          onPressed: () => _confirmDelete(context, account),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(context, null),
        icon: const Icon(Icons.add),
        label: const Text('Add Account'),
      ),
    );
  }

  Future<void> _openEditor(BuildContext context, EmoncmsAccount? existing) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AccountEditorScreen(
          appState: appState,
          existing: existing,
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, EmoncmsAccount account) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Account'),
        content: Text('Remove "${account.name}" and its saved settings?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed == true) {
      try {
        await appState.deleteAccount(account.id);
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(EmoncmsApi.sanitizeErrorMessage(e))),
          );
        }
      }
    }
  }
}

enum _LoginMethod { credentials, apiKey }

class AccountEditorScreen extends StatefulWidget {
  const AccountEditorScreen({
    super.key,
    required this.appState,
    this.existing,
  });

  final AppState appState;
  final EmoncmsAccount? existing;

  @override
  State<AccountEditorScreen> createState() => _AccountEditorScreenState();
}

class _AccountEditorScreenState extends State<AccountEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  late _LoginMethod _loginMethod;

  late final TextEditingController _nameCtrl;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _usernameCtrl;
  late final TextEditingController _passwordCtrl;
  late final TextEditingController _apiKeyCtrl;
  late final TextEditingController _writeApiKeyCtrl;
  late final TextEditingController _gravatarEmailCtrl;
  late final TextEditingController _unitCostCtrl;

  late bool _useSsl;
  late String _currency;
  bool _obscurePassword = true;
  bool _obscureReadKey = true;
  bool _obscureWriteKey = true;
  late bool _gravatarDisabled;
  bool _busy = false;
  String? _statusMessage;
  bool _statusSucceeded = false;

  static const _currencies = ['£', '\$', '€', '¥', 'kr'];

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    // Default to Username & Password when adding a new account; API Key when editing existing.
    _loginMethod = e == null ? _LoginMethod.credentials : _LoginMethod.apiKey;
    _nameCtrl = TextEditingController(
      text: e?.name ?? '',
    );
    _hostCtrl = TextEditingController(text: e?.host ?? 'emoncms.org');
    _usernameCtrl = TextEditingController();
    _passwordCtrl = TextEditingController();
    _apiKeyCtrl = TextEditingController(text: e?.apiKey ?? '');
    _writeApiKeyCtrl = TextEditingController(text: e?.writeApiKey ?? '');
    _gravatarEmailCtrl = TextEditingController();
    _unitCostCtrl = TextEditingController(text: (e?.unitCost ?? 0.25).toString());
    _useSsl = e?.useSsl ?? true;
    _gravatarDisabled = e?.gravatarDisabled ?? false;
    _currency = e != null && _currencies.contains(e.currencySymbol) ? e.currencySymbol : '£';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _hostCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _apiKeyCtrl.dispose();
    _writeApiKeyCtrl.dispose();
    _gravatarEmailCtrl.dispose();
    _unitCostCtrl.dispose();
    super.dispose();
  }

  EmoncmsAccount _buildDraft({
    String? overrideApiKey,
    String? overrideWriteApiKey,
    String? overrideGravatarHash,
    String? fallbackName,
  }) {
    final enteredName = _nameCtrl.text.trim();
    final resolvedName = enteredName.isNotEmpty
        ? enteredName
        : (fallbackName != null && fallbackName.isNotEmpty
            ? fallbackName
            : 'Emoncms ${widget.appState.accounts.length + 1}');
    final rawWriteKey = (overrideWriteApiKey ?? _writeApiKeyCtrl.text).trim();
    final typedGravatar = GravatarHelper.hashFromAddress(_gravatarEmailCtrl.text);
    final bool resolvedGravatarDisabled;
    final String? resolvedGravatar;
    if (typedGravatar != null) {
      resolvedGravatarDisabled = false;
      resolvedGravatar = typedGravatar;
    } else if (_gravatarDisabled) {
      resolvedGravatarDisabled = true;
      resolvedGravatar = null;
    } else {
      resolvedGravatarDisabled = false;
      resolvedGravatar = overrideGravatarHash ?? widget.existing?.gravatarHash;
    }
    return EmoncmsAccount(
      id: widget.existing?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
      name: resolvedName,
      host: _hostCtrl.text.trim(),
      apiKey: (overrideApiKey ?? _apiKeyCtrl.text).trim(),
      writeApiKey: rawWriteKey.isNotEmpty ? rawWriteKey : null,
      gravatarHash: resolvedGravatar,
      gravatarDisabled: resolvedGravatarDisabled,
      useSsl: _useSsl,
      unitCost: double.tryParse(_unitCostCtrl.text.trim()) ?? 0.25,
      currencySymbol: _currency,
      feedOverrides: widget.existing?.feedOverrides ?? const {},
    );
  }

  Future<void> _scanQr() async {
    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScannerScreen()),
    );
    if (raw == null || !mounted) return;
    final parsed = EmoncmsAccount.parseQrCode(raw);
    if (parsed != null) {
      final scheme = parsed.useSsl ? 'https' : 'http';
      final isInsecureRemote = !parsed.useSsl && !parsed.isLocalHost;
      setState(() {
        _loginMethod = _LoginMethod.apiKey;
        _hostCtrl.text = parsed.host;
        _apiKeyCtrl.text = parsed.apiKey;
        _useSsl = parsed.useSsl;
        _statusSucceeded = !isInsecureRemote;
        _statusMessage = isInsecureRemote
            ? 'Warning: QR code points to $scheme://${parsed.host} over unencrypted HTTP. '
                'Verify you trust this server and enable HTTPS before saving.'
            : 'Filled $scheme://${parsed.host} and API key from QR code. Review before saving.';
      });
    } else {
      setState(() {
        _statusSucceeded = false;
        _statusMessage = 'Invalid Emoncms QR code.';
      });
    }
  }

  Future<bool> _confirmInsecureHttpAction({required bool sendingPassword}) async {
    final host = EmoncmsAccount.normalizeHostString(_hostCtrl.text);
    final isLocal = EmoncmsAccount.isLocalNetworkHost(host);
    final detail = sendingPassword
        ? (isLocal
            ? 'You are signing in to http://$host over unencrypted HTTP. Your password and API keys will be transmitted in plaintext on your local network.'
            : 'WARNING: You are signing in to http://$host over unencrypted HTTP on a non-local host. Your password and API keys could be intercepted.')
        : 'WARNING: http://$host is a non-local server with HTTPS disabled. Your API key and energy data will be sent unencrypted.';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unencrypted HTTP Connection'),
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Continue Anyway'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _signInWithCredentials() async {
    if (!_formKey.currentState!.validate()) return;
    final host = _hostCtrl.text.trim();
    if (!_useSsl) {
      if (EmoncmsAccount.isEmoncmsOrgHost(host)) {
        setState(() {
          _statusSucceeded = false;
          _statusMessage = 'HTTPS is required for emoncms.org.';
        });
        return;
      }
      final confirmed = await _confirmInsecureHttpAction(sendingPassword: true);
      if (!confirmed || !mounted) return;
    }

    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final typedGravatar = GravatarHelper.hashFromAddress(_gravatarEmailCtrl.text);
      final shouldFetchGravatar =
          widget.appState.gravatarEnabled && (typedGravatar != null || !_gravatarDisabled);
      final auth = await widget.appState.api.authenticate(
        host: host,
        useSsl: _useSsl,
        username: _usernameCtrl.text.trim(),
        password: _passwordCtrl.text,
        fetchGravatar: shouldFetchGravatar,
      );

      final isFirst = widget.appState.accounts.isEmpty;
      final account = _buildDraft(
        overrideApiKey: auth.readApiKey,
        overrideWriteApiKey: auth.writeApiKey,
        overrideGravatarHash: shouldFetchGravatar ? auth.gravatarHash : null,
        fallbackName: _usernameCtrl.text.trim(),
      );
      await widget.appState.saveAccount(account);
      if (isFirst) {
        widget.appState.setDestination(widget.appState.initialDestination, recordHistory: false);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            account.canWrite
                ? 'Signed in to ${account.normalizedHost} (Read & Write enabled)'
                : 'Signed in to ${account.normalizedHost}',
          ),
        ),
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusSucceeded = false;
        _statusMessage = EmoncmsApi.sanitizeErrorMessage(e);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _testApiKeyConnection() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final feeds = await widget.appState.api.fetchFeeds(_buildDraft());
      if (!mounted) return;
      setState(() {
        _statusSucceeded = true;
        _statusMessage = 'Connected! Found ${feeds.length} feeds.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusSucceeded = false;
        _statusMessage = EmoncmsApi.sanitizeErrorMessage(e);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveApiKeyAccount() async {
    if (!_formKey.currentState!.validate()) return;
    final host = _hostCtrl.text.trim();
    if (!_useSsl) {
      if (EmoncmsAccount.isEmoncmsOrgHost(host)) {
        setState(() {
          _statusSucceeded = false;
          _statusMessage = 'HTTPS is required for emoncms.org.';
        });
        return;
      }
      if (!EmoncmsAccount.isLocalNetworkHost(host)) {
        final confirmed = await _confirmInsecureHttpAction(sendingPassword: false);
        if (!confirmed || !mounted) return;
      }
    }
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final account = _buildDraft();
      final isFirst = widget.appState.accounts.isEmpty;
      await widget.appState.saveAccount(account);
      if (isFirst) {
        widget.appState.setDestination(widget.appState.initialDestination, recordHistory: false);
      }
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusSucceeded = false;
        _statusMessage = EmoncmsApi.sanitizeErrorMessage(e);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCredentials = _loginMethod == _LoginMethod.credentials;
    final hasLinkedGravatar =
        !_gravatarDisabled && widget.existing?.gravatarHash != null;
    final hostIsLocal = EmoncmsAccount.isLocalNetworkHost(_hostCtrl.text);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'Sign In to Emoncms' : 'Edit Account'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<_LoginMethod>(
              segments: const [
                ButtonSegment(
                  value: _LoginMethod.credentials,
                  icon: Icon(Icons.person_outline),
                  label: Text('Username & Password'),
                ),
                ButtonSegment(
                  value: _LoginMethod.apiKey,
                  icon: Icon(Icons.key_outlined),
                  label: Text('API Key / QR'),
                ),
              ],
              selected: {_loginMethod},
              onSelectionChanged: (selection) {
                setState(() {
                  _loginMethod = selection.first;
                  _statusMessage = null;
                });
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _hostCtrl,
              keyboardType: TextInputType.url,
              autocorrect: false,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Emoncms Server Host',
                hintText: 'emoncms.org or 192.168.1.50/emoncms',
                helperText: 'Without http:// or https://',
                prefixIcon: Icon(Icons.dns_outlined),
                border: OutlineInputBorder(),
              ),
              validator: EmoncmsAccount.validateHost,
            ),
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Use HTTPS (SSL)'),
              subtitle: const Text('Required for emoncms.org; disable only for local HTTP emonPi'),
              value: _useSsl,
              onChanged: (v) => setState(() => _useSsl = v),
            ),
            if (!_useSsl) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: (hostIsLocal ? Colors.amber : Colors.red).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: hostIsLocal ? Colors.amber : Colors.redAccent,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: hostIsLocal ? Colors.amber : Colors.redAccent,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        hostIsLocal
                            ? 'HTTP is unencrypted. Only use on a trusted local network.'
                            : 'Warning: HTTP is disabled for emoncms.org and unsafe on public servers. Enable HTTPS.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            if (isCredentials) ...[
              TextFormField(
                controller: _usernameCtrl,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                autofillHints: const [AutofillHints.username],
                decoration: const InputDecoration(
                  labelText: 'Username',
                  prefixIcon: Icon(Icons.person_outline),
                  border: OutlineInputBorder(),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Enter your Emoncms username' : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _passwordCtrl,
                obscureText: _obscurePassword,
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: const [AutofillHints.password],
                decoration: InputDecoration(
                  labelText: 'Password',
                  helperText: 'Used once to fetch your Read & Write API keys (password is not stored)',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    icon: Icon(_obscurePassword ? Icons.visibility : Icons.visibility_off),
                    onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                  ),
                  border: const OutlineInputBorder(),
                ),
                validator: (v) => (v == null || v.isEmpty) ? 'Enter your password' : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Account Label (optional)',
                  hintText: 'e.g. Home emonPi or Emoncms.org',
                  prefixIcon: Icon(Icons.label_outline),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _gravatarEmailCtrl,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: 'Gravatar Email (optional)',
                  hintText: hasLinkedGravatar
                      ? 'Gravatar linked (enter new email to replace)'
                      : 'Leave blank to auto-detect from Emoncms',
                  helperText: 'Used only as a SHA-256 hash to display your account avatar',
                  prefixIcon: const Icon(Icons.account_circle_outlined),
                  suffixIcon: hasLinkedGravatar
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          tooltip: 'Remove linked Gravatar',
                          onPressed: () => setState(() {
                            _gravatarDisabled = true;
                            _gravatarEmailCtrl.clear();
                          }),
                        )
                      : null,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _busy ? null : _signInWithCredentials,
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.login),
                label: const Text('Sign In'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _busy ? null : _scanQr,
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Or Scan QR Code Instead'),
              ),
            ] else ...[
              OutlinedButton.icon(
                onPressed: _busy ? null : _scanQr,
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Scan QR Code from Emoncms My Account'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Account Name',
                  hintText: 'Home emonPi or emoncms.org',
                  prefixIcon: Icon(Icons.label_outline),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _apiKeyCtrl,
                obscureText: _obscureReadKey,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'Read API Key',
                  hintText: '32-character Read API key',
                  prefixIcon: const Icon(Icons.key_outlined),
                  suffixIcon: IconButton(
                    icon: Icon(_obscureReadKey ? Icons.visibility : Icons.visibility_off),
                    tooltip: _obscureReadKey ? 'Show key' : 'Hide key',
                    onPressed: () => setState(() => _obscureReadKey = !_obscureReadKey),
                  ),
                  border: const OutlineInputBorder(),
                ),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter Read API key' : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _writeApiKeyCtrl,
                obscureText: _obscureWriteKey,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'Read-Write API Key (optional)',
                  hintText: '32-character Read & Write API key',
                  helperText: 'Optional: required to save, rename, or delete graphs',
                  prefixIcon: const Icon(Icons.vpn_key_outlined),
                  suffixIcon: IconButton(
                    icon: Icon(_obscureWriteKey ? Icons.visibility : Icons.visibility_off),
                    tooltip: _obscureWriteKey ? 'Show key' : 'Hide key',
                    onPressed: () => setState(() => _obscureWriteKey = !_obscureWriteKey),
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _gravatarEmailCtrl,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: 'Gravatar Email (optional)',
                  hintText: hasLinkedGravatar
                      ? 'Gravatar linked (enter new email to replace)'
                      : 'Email linked to your Emoncms Gravatar',
                  helperText: 'Used only as a SHA-256 hash to display your account avatar',
                  prefixIcon: const Icon(Icons.account_circle_outlined),
                  suffixIcon: hasLinkedGravatar
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          tooltip: 'Remove linked Gravatar',
                          onPressed: () => setState(() {
                            _gravatarDisabled = true;
                            _gravatarEmailCtrl.clear();
                          }),
                        )
                      : null,
                  border: const OutlineInputBorder(),
                ),
              ),
              const Divider(height: 28),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      controller: _unitCostCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Unit Cost (per kWh)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _currency,
                      decoration: const InputDecoration(
                        labelText: 'Currency',
                        border: OutlineInputBorder(),
                      ),
                      items: _currencies
                          .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _currency = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _testApiKeyConnection,
                      icon: _busy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.wifi_find),
                      label: const Text('Test'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _saveApiKeyAccount,
                      icon: const Icon(Icons.save),
                      label: const Text('Save Account'),
                    ),
                  ),
                ],
              ),
            ],
            if (_statusMessage != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: (_statusSucceeded ? Colors.green : Colors.red).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _statusSucceeded ? Colors.green : Colors.redAccent,
                  ),
                ),
                child: Text(_statusMessage!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
