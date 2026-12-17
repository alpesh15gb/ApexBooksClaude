import 'package:material_ui/material_ui.dart';

/// Shows the suggestions of the [RawAutocomplete] that owns [field] again,
/// for example after Escape closed them. Does nothing while the field has no
/// focus (focusing it opens them anyway).
void reopenSuggestions(FocusNode field) {
  final context = field.context;
  if (field.hasFocus && context != null) Actions.maybeInvoke(context, const AutocompleteFirstOptionIntent());
}
