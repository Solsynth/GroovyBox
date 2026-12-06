import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/provider_options.dart';
import 'package:material_ui/material_ui.dart';

/// Renders a provider's declared settings, for both the setup form and the
/// library settings sheet.
///
/// The values map is owned by the caller; [onChanged] reports one key at a
/// time so a screen can keep it in its own state and persist it on save.
class ProviderOptionsForm extends StatelessWidget {
  const ProviderOptionsForm({
    super.key,
    required this.options,
    required this.values,
    required this.onChanged,
    this.enabled = true,
  });

  final List<ProviderOption> options;
  final Map<String, String> values;
  final void Function(String key, String value) onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < options.length; index++) ...[
          if (index > 0) const SizedBox(height: SolSpace.md),
          _option(context, options[index]),
        ],
      ],
    );
  }

  Widget _option(BuildContext context, ProviderOption option) {
    final value = option.valueIn(values);
    final description = option.displayDescription;
    switch (option.type) {
      case ProviderOptionType.toggle:
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: value == 'true',
          onChanged: enabled
              ? (on) => onChanged(option.key, on ? 'true' : 'false')
              : null,
          title: Text(option.displayLabel),
          subtitle: description == null ? null : Text(description),
        );
      case ProviderOptionType.text:
        return TextFormField(
          initialValue: value,
          enabled: enabled,
          decoration: InputDecoration(
            labelText: option.displayLabel,
            helperText: description,
          ),
          onChanged: (next) => onChanged(option.key, next),
        );
      case ProviderOptionType.choice:
        return DropdownButtonFormField<String>(
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: option.displayLabel,
            helperText: description,
          ),
          items: [
            for (final choice in option.choices)
              DropdownMenuItem(
                value: choice.value,
                child: Text(choice.displayLabel),
              ),
          ],
          onChanged: enabled
              ? (next) {
                  if (next != null) onChanged(option.key, next);
                }
              : null,
        );
    }
  }
}
