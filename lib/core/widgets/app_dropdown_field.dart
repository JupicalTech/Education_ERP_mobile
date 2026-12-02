import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';

/// A themed dropdown form field using [MenuAnchor] and [InputDecorator]
/// that matches the app's [InputDecorationTheme] across mobile and desktop.
class AppDropdownField<T> extends StatelessWidget {
  const AppDropdownField({
    super.key,
    required this.label,
    required this.items,
    required this.value,
    required this.onChanged,
    this.itemLabel,
    this.prefixIcon,
    this.hint,
    this.isRequired = false,
    this.validator,
    this.enabled = true,
  });

  final String label;
  final List<T> items;
  final T? value;
  final ValueChanged<T>? onChanged;
  final String Function(T)? itemLabel;
  final IconData? prefixIcon;
  final String? hint;
  final bool isRequired;
  final FormFieldValidator<T>? validator;
  final bool enabled;

  String _labelFor(T item) => itemLabel?.call(item) ?? item.toString();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final displayLabel = isRequired ? '$label *' : label;
    final hasValue = value != null && items.contains(value);
    final selectedValue = hasValue ? value as T : null;

    return FormField<T>(
      initialValue: selectedValue,
      enabled: enabled,
      validator: (_) => validator?.call(selectedValue),
      builder: (field) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final itemWidth = (constraints.maxWidth - 40).clamp(
              0.0,
              double.infinity,
            );
            return MenuAnchor(
              alignmentOffset: const Offset(0, 6),
              style: MenuStyle(
                backgroundColor: WidgetStatePropertyAll(colorScheme.surface),
                surfaceTintColor: const WidgetStatePropertyAll(
                  Colors.transparent,
                ),
                elevation: const WidgetStatePropertyAll(4),
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                ),
                shape: WidgetStatePropertyAll(
                  RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    side: BorderSide(color: colorScheme.outlineVariant),
                  ),
                ),
                maximumSize: WidgetStatePropertyAll(
                  Size(constraints.maxWidth, 260),
                ),
                minimumSize: WidgetStatePropertyAll(
                  Size(constraints.maxWidth, 0),
                ),
              ),
              menuChildren: [
                for (final item in items)
                  MenuItemButton(
                    style: MenuItemButton.styleFrom(
                      backgroundColor: item == selectedValue
                          ? colorScheme.primaryContainer.withValues(alpha: 0.45)
                          : null,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          AppSpacing.radiusSm,
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.md,
                      ),
                    ),
                    onPressed: enabled && onChanged != null
                        ? () {
                            field.didChange(item);
                            onChanged!(item);
                          }
                        : null,
                    child: SizedBox(
                      width: itemWidth,
                      child: Text(
                        _labelFor(item),
                        style: textTheme.bodyLarge?.copyWith(
                          fontWeight: item == selectedValue
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                    ),
                  ),
              ],
              builder: (context, controller, child) {
                final isOpen = controller.isOpen;
                return InkWell(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  onTap: enabled
                      ? () {
                          if (isOpen) {
                            controller.close();
                          } else {
                            controller.open();
                          }
                        }
                      : null,
                  child: InputDecorator(
                    isFocused: isOpen,
                    isEmpty: selectedValue == null,
                    decoration: InputDecoration(
                      labelText: displayLabel,
                      hintText: hint,
                      enabled: enabled,
                      prefixIcon: prefixIcon != null ? Icon(prefixIcon) : null,
                      errorText: field.errorText,
                      suffixIcon: Icon(
                        isOpen
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                      ),
                    ),
                    child: selectedValue != null
                        ? Text(
                            _labelFor(selectedValue),
                            style: enabled
                                ? textTheme.bodyLarge
                                : textTheme.bodyLarge?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                          )
                        : const SizedBox.shrink(),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}
