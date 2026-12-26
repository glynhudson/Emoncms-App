import 'package:material_ui/material_ui.dart';

import '../models/emoncms_account.dart';
import '../services/app_state.dart';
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
                      'Add your emoncms.org account or local emonPi server to view All Feeds, MyElectric, MyElectricFlow, and MyHeatpump dashboards.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: () => _openEditor(context, null),
                      icon: const Icon(Icons.add),
                      label: const Text('Add Emoncms Account'),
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
                    leading: CircleAvatar(
                      backgroundColor: isActive
                          ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.2)
                          : Theme.of(context).colorScheme.surfaceContainerHighest,
                      child: Icon(
                        isActive ? Icons.check_circle : Icons.dns_outlined,
                        color: isActive ? Theme.of(context).colorScheme.primary : null,
                      ),
                    ),
                    title: Text(
                      account.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '${account.baseUrl}\nAPI key: ${account.apiKey.isEmpty ? '(not set)' : '••••${account.apiKey.substring(account.apiKey.length > 4 ? account.apiKey.length - 4 : 0)}'}',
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
      await appState.deleteAccount(account.id);
    }
  }
}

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
  late final TextEditingController _nameCtrl;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _apiKeyCtrl;
  late final TextEditingController _unitCostCtrl;
  late bool _useSsl;
  late String _currency;
  bool _testing = false;
  String? _testMessage;
  bool _testSucceeded = false;

  static const _currencies = ['£', '\$', '€', '¥', 'kr'];

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(
      text: e?.name ?? 'Emoncms ${widget.appState.accounts.length + 1}',
    );
    _hostCtrl = TextEditingController(text: e?.host ?? 'emoncms.org');
    _apiKeyCtrl = TextEditingController(text: e?.apiKey ?? '');
    _unitCostCtrl = TextEditingController(text: (e?.unitCost ?? 0.25).toString());
    _useSsl = e?.useSsl ?? true;
    _currency = e != null && _currencies.contains(e.currencySymbol) ? e.currencySymbol : '£';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _hostCtrl.dispose();
    _apiKeyCtrl.dispose();
    _unitCostCtrl.dispose();
    super.dispose();
  }

  EmoncmsAccount _buildDraft() {
    return EmoncmsAccount(
      id: widget.existing?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
      name: _nameCtrl.text.trim().isEmpty ? 'Emoncms' : _nameCtrl.text.trim(),
      host: _hostCtrl.text.trim(),
      apiKey: _apiKeyCtrl.text.trim(),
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
      setState(() {
        _hostCtrl.text = parsed.host;
        _apiKeyCtrl.text = parsed.apiKey;
        _useSsl = parsed.useSsl;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Filled server URL and API key from QR code')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid Emoncms QR code')),
      );
    }
  }

  Future<void> _testConnection() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _testing = true;
      _testMessage = null;
    });
    try {
      final feeds = await widget.appState.api.fetchFeeds(_buildDraft());
      if (!mounted) return;
      setState(() {
        _testSucceeded = true;
        _testMessage = 'Connected! Found ${feeds.length} feeds.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testSucceeded = false;
        _testMessage = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() => _testing = false);
      }
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final account = _buildDraft();
    final isFirst = widget.appState.accounts.isEmpty;
    await widget.appState.saveAccount(account);
    if (isFirst) {
      widget.appState.setDestination(AppDestination.myElectric);
    }
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'Add Account' : 'Edit Account'),
        actions: [
          TextButton(
            onPressed: _save,
            child: const Text('SAVE'),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            OutlinedButton.icon(
              onPressed: _scanQr,
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Scan QR Code from Emoncms My Account'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
            const SizedBox(height: 18),
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Account Name',
                hintText: 'Home emonPi or emoncms.org',
                border: OutlineInputBorder(),
              ),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _hostCtrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Emoncms Host / Path',
                hintText: 'emoncms.org or 192.168.1.50/emoncms',
                helperText: 'Without http:// or https://',
                border: OutlineInputBorder(),
              ),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter server host' : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _apiKeyCtrl,
              decoration: const InputDecoration(
                labelText: 'Read API Key',
                hintText: '32-character Read API key',
                border: OutlineInputBorder(),
              ),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter Read API key' : null,
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Use HTTPS (SSL)'),
              subtitle: const Text('Enable for emoncms.org; disable for local HTTP emonPi'),
              value: _useSsl,
              onChanged: (v) => setState(() => _useSsl = v),
            ),
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    controller: _unitCostCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Electricity Unit Cost (per kWh)',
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
                    onPressed: _testing ? null : _testConnection,
                    icon: _testing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.wifi_find),
                    label: const Text('Test Connection'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.save),
                    label: const Text('Save Account'),
                  ),
                ),
              ],
            ),
            if (_testMessage != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: (_testSucceeded ? Colors.green : Colors.red).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _testSucceeded ? Colors.green : Colors.redAccent,
                  ),
                ),
                child: Text(_testMessage!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
