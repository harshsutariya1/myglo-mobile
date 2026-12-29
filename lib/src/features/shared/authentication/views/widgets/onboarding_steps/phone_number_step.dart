import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../../core/theme/app_theme.dart';
import '../../../../../../core/utils/phone_countries.dart';
import '../../../../../../core/utils/phone_numbers.dart';
import 'country_code_sheet.dart';

class PhoneNumberStep extends StatelessWidget {
  final TextEditingController phoneController;
  final GlobalKey<FormState> formKey;
  final PhoneCountry country;
  final ValueChanged<PhoneCountry> onCountryChanged;

  const PhoneNumberStep({
    super.key,
    required this.phoneController,
    required this.formKey,
    required this.country,
    required this.onCountryChanged,
  });

  Future<void> _pickCountry(BuildContext context) async {
    final chosen = await showCountryCodeSheet(context, selected: country);
    if (chosen != null) onCountryChanged(chosen);
  }

  /// A number typed, pasted or autofilled with its own `+` country code
  /// moves that code into the picker.
  void _adoptTypedCountry(String value) {
    if (!value.trimLeft().startsWith('+')) return;
    final e164 = PhoneNumbers.toE164In(country, value);
    if (e164 == null) return;
    final typed = PhoneCountry.ofNumber(e164, preferred: country)!;
    final national = e164.substring(1 + typed.dialCode.length);
    phoneController.value = TextEditingValue(
      text: national,
      selection: TextSelection.collapsed(offset: national.length),
    );
    onCountryChanged(typed);
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'What\'s your number?',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: context.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 32),
          TextFormField(
            controller: phoneController,
            decoration: InputDecoration(
              labelText: 'Mobile number',
              border: const UnderlineInputBorder(),
              prefixIcon: _CountryCodeButton(country: country, onTap: () => _pickCountry(context)),
            ),
            onChanged: _adoptTypedCountry,
            keyboardType: TextInputType.phone,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            autofillHints: const [AutofillHints.telephoneNumber],
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[\d+\s()-]')),
              LengthLimitingTextInputFormatter(20),
            ],
            validator: (value) => PhoneNumbers.validateRequiredIn(country, value),
          ),
        ],
      ),
    );
  }
}

class _CountryCodeButton extends StatelessWidget {
  const _CountryCodeButton({required this.country, required this.onTap});

  final PhoneCountry country;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Country code, ${country.name} +${country.dialCode}',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(country.flag, style: const TextStyle(fontSize: 20)),
              const SizedBox(width: 6),
              Text(
                '+${country.dialCode}',
                style: TextStyle(fontSize: 16, color: context.colorScheme.onSurface),
              ),
              Icon(Icons.arrow_drop_down, color: context.colorScheme.onSurface),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}
