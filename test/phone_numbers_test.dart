import 'package:flutter_test/flutter_test.dart';
import 'package:myglo/src/core/utils/phone_countries.dart';
import 'package:myglo/src/core/utils/phone_numbers.dart';

void main() {
  group('PhoneNumbers.toE164', () {
    test('Australian mobiles, however they are typed', () {
      for (final input in ['0412 345 678', '0412345678', '(0412) 345-678', '+61 412 345 678', '61412345678', ' 0412.345.678 ']) {
        expect(PhoneNumbers.toE164(input), '+61412345678', reason: input);
      }
    });

    test('other countries need their country code', () {
      expect(PhoneNumbers.toE164('+64 21 123 4567'), '+64211234567');
      expect(PhoneNumbers.toE164('+91 98765 43210'), '+919876543210');
      expect(PhoneNumbers.toE164('021 123 4567'), isNull);
    });

    test('refuses what cannot be texted', () {
      for (final input in [null, '', '   ', '0412', '04123456789', '07 5555 1234', '+0412345678', '+61', 'abc', '+61412345678901234']) {
        expect(PhoneNumbers.toE164(input), isNull, reason: '$input');
      }
    });
  });

  group('with a country picker', () {
    PhoneCountry country(String iso) => PhoneCountry.all.singleWhere((c) => c.isoCode == iso);

    test('adds the country code and drops the local leading zero', () {
      for (final input in ['0412 345 678', '412 345 678', '+61 412 345 678', '+61 0412 345 678']) {
        expect(PhoneNumbers.toE164In(PhoneCountry.australia, input), '+61412345678', reason: input);
      }
      expect(PhoneNumbers.toE164In(PhoneCountry.australia, '(07) 5555 1234'), '+61755551234');
      expect(PhoneNumbers.toE164In(country('GB'), '07400 123456'), '+447400123456');
      expect(PhoneNumbers.toE164In(country('IT'), '06 1234 5678'), '+390612345678');
    });

    test('a typed country code beats the picker', () {
      expect(PhoneNumbers.toE164In(PhoneCountry.australia, '+91 98765 43210'), '+919876543210');
    });

    test('refuses implausible numbers', () {
      for (final input in ['', '0412', '04123456789', '0112345678', 'call me']) {
        expect(PhoneNumbers.validateRequiredIn(PhoneCountry.australia, input), isNotNull, reason: input);
      }
      expect(PhoneNumbers.validateRequiredIn(country('IN'), '123'), 'Enter a valid phone number');
      expect(PhoneNumbers.validateRequiredIn(country('IN'), '9876543210'), isNull);
    });

    test('finds a number\'s country, keeping the chosen one when a code is shared', () {
      expect(PhoneCountry.ofNumber('+18765551234')?.isoCode, 'JM');
      expect(PhoneCountry.ofNumber('+12125551234', preferred: country('US'))?.isoCode, 'US');
      expect(PhoneCountry.ofNumber('+12125551234', preferred: country('CA'))?.isoCode, 'CA');
    });

    test('the list starts with Australia and has no duplicates or bad codes', () {
      expect(PhoneCountry.all.first.isoCode, 'AU');
      expect(PhoneCountry.all.map((c) => c.isoCode).toSet(), hasLength(PhoneCountry.all.length));
      expect(PhoneCountry.all.every((c) => RegExp(r'^[1-9]\d{0,3}$').hasMatch(c.dialCode)), isTrue);
      expect(PhoneCountry.australia.flag, '🇦🇺');
    });
  });

  test('same compares numbers, not how they were typed', () {
    expect(PhoneNumbers.same('0412 345 678', '+61412345678'), isTrue);
    expect(PhoneNumbers.same('0412 345 678', '0412 345 679'), isFalse);
    expect(PhoneNumbers.same('', ''), isFalse);
    expect(PhoneNumbers.same(null, '+61412345678'), isFalse);
  });

  test('validateRequired: a phone number is mandatory and must be plausible', () {
    expect(PhoneNumbers.validateRequired(null), 'Phone number is required');
    expect(PhoneNumbers.validateRequired('   '), 'Phone number is required');
    expect(PhoneNumbers.validateRequired('12345'), contains('valid phone number'));
    expect(PhoneNumbers.validateRequired('call me'), contains('valid phone number'));
    expect(PhoneNumbers.validateRequired('0412 345 678'), isNull);
    expect(PhoneNumbers.validateRequired('+61 412 345 678'), isNull);
    expect(PhoneNumbers.validateRequired('(07) 5555 1234'), isNull);
  });

  test('display writes Australian mobiles the local way and leaves the rest', () {
    expect(PhoneNumbers.display('+61412345678'), '0412 345 678');
    expect(PhoneNumbers.display('0412345678'), '0412 345 678');
    expect(PhoneNumbers.display('+64211234567'), '+64211234567');
    expect(PhoneNumbers.display('07 5555 1234'), '07 5555 1234');
    expect(PhoneNumbers.display(null), '');
  });
}
