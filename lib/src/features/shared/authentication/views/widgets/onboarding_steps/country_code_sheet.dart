import 'package:flutter/material.dart';

import '../../../../../../core/theme/app_theme.dart';
import '../../../../../../core/utils/phone_countries.dart';

/// Lets the user pick the country their phone number belongs to. Null if
/// they close the sheet without choosing.
Future<PhoneCountry?> showCountryCodeSheet(BuildContext context, {required PhoneCountry selected}) {
  return showModalBottomSheet<PhoneCountry>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _CountryCodeSheet(selected: selected),
  );
}

class _CountryCodeSheet extends StatefulWidget {
  const _CountryCodeSheet({required this.selected});

  final PhoneCountry selected;

  @override
  State<_CountryCodeSheet> createState() => _CountryCodeSheetState();
}

class _CountryCodeSheetState extends State<_CountryCodeSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final countries = PhoneCountry.all.where((country) => country.matches(_query)).toList();
    return Padding(
      // Keeps the list above the keyboard while searching.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: 0.85,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: TextField(
                onChanged: (value) => setState(() => _query = value),
                autocorrect: false,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  hintText: 'Search country or code',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
            ),
            Expanded(
              child: countries.isEmpty
                  ? const Center(child: Text('No country found'))
                  : ListView.builder(
                      itemCount: countries.length,
                      padding: EdgeInsets.only(bottom: MediaQuery.viewPaddingOf(context).bottom),
                      itemBuilder: (context, index) {
                        final country = countries[index];
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                          leading: ExcludeSemantics(
                            child: Text(country.flag, style: const TextStyle(fontSize: 24)),
                          ),
                          title: Text(country.name),
                          trailing: Text('+${country.dialCode}', style: const TextStyle(fontSize: 15)),
                          selected: country.isoCode == widget.selected.isoCode,
                          selectedColor: context.colorScheme.onSurface,
                          selectedTileColor: context.colorScheme.onSurface.withValues(alpha: 0.06),
                          onTap: () => Navigator.of(context).pop(country),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
