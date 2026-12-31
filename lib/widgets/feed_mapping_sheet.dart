import 'package:material_ui/material_ui.dart';

import '../models/emoncms_feed.dart';
import '../services/app_state.dart';
import '../services/credential_store.dart';
import '../services/emoncms_api.dart';

class FeedRoleSpec {
  const FeedRoleSpec({
    required this.roleKey,
    required this.label,
    required this.resolvedFeed,
  });

  final String roleKey;
  final String label;
  final EmoncmsFeed? resolvedFeed;
}

/// Reusable bottom sheet to pick or reset feed mappings for any dashboard.
Future<bool> showFeedMappingSheet(
  BuildContext context, {
  required String title,
  required AppState appState,
  required List<FeedRoleSpec> roles,
}) async {
  final account = appState.activeAccount;
  if (account == null) return false;

  final feeds = appState.feeds;
  final working = Map<String, int?>.fromEntries(
    roles.map((r) => MapEntry(r.roleKey, account.feedOverrides[r.roleKey])),
  );
  var saving = false;
  String? saveError;

  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.92,
        builder: (_, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '$title Feeds',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                  FilledButton(
                    onPressed: saving
                        ? null
                        : () async {
                            setModalState(() {
                              saving = true;
                              saveError = null;
                            });
                            final current = appState.activeAccount ?? account;
                            final updated = Map<String, int>.from(current.feedOverrides);
                            for (final entry in working.entries) {
                              if (entry.value == null) {
                                updated.remove(entry.key);
                              } else {
                                updated[entry.key] = entry.value!;
                              }
                            }
                            try {
                              await appState.saveAccount(
                                current.copyWith(feedOverrides: updated),
                              );
                              if (!ctx.mounted) return;
                              Navigator.pop(ctx, true);
                            } on CredentialStorageException catch (e) {
                              if (!ctx.mounted) return;
                              setModalState(() {
                                saving = false;
                                saveError = e.message;
                              });
                            } catch (e) {
                              if (!ctx.mounted) return;
                              setModalState(() {
                                saving = false;
                                saveError =
                                    'Could not save feed mappings: ${EmoncmsApi.sanitizeErrorMessage(e)}';
                              });
                            }
                          },
                    child: Text(saving ? 'Saving…' : 'Save'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (saveError != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  saveError!,
                  style: TextStyle(
                    color: Theme.of(ctx).colorScheme.onErrorContainer,
                    fontSize: 13,
                  ),
                ),
              ),
            Expanded(
              child: ListView.builder(
                controller: scrollCtrl,
                padding: const EdgeInsets.all(16),
                itemCount: roles.length,
                itemBuilder: (_, i) {
                  final role = roles[i];
                  final currentOverride = working[role.roleKey];
                  final hasValidOverride =
                      currentOverride != null && feeds.any((f) => f.id == currentOverride);
                  final autoLabel = role.resolvedFeed != null
                      ? 'Auto (${role.resolvedFeed!.name})'
                      : 'Auto (not detected)';

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: DropdownButtonFormField<int?>(
                      initialValue: hasValidOverride ? currentOverride : null,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: role.label,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        DropdownMenuItem<int?>(
                          value: null,
                          child: Text(autoLabel, overflow: TextOverflow.ellipsis),
                        ),
                        ...feeds.map(
                          (f) => DropdownMenuItem<int?>(
                            value: f.id,
                            child: Text(
                              '${f.name}${f.tag.isNotEmpty ? ' (${f.tag})' : ''} — ${f.formattedValue}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: saving
                          ? null
                          : (val) {
                              setModalState(() {
                                working[role.roleKey] = val;
                              });
                            },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );

  return saved == true;
}
