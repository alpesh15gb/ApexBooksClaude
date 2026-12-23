import 'package:drift/drift.dart';

import 'db.dart';
import 'txn_type.dart';

/// The business that issues the documents.
class BusinessProfile {
  const BusinessProfile({
    this.name = '',
    this.gstin = '',
    this.stateCode = '',
    this.phone = '',
    this.email = '',
    this.address = '',
    this.pan = '',
    this.businessType = '',
    this.upiId = '',
    this.bankName = '',
    this.accountNo = '',
    this.ifsc = '',
    this.accountHolder = '',
    this.terms = 'Goods once sold will not be taken back.\nSubject to local jurisdiction.',
    this.signatory = '',
    this.showUpiQr = true,
    this.showBankDetails = true,
    this.signatureImage = '',
    this.logoImage = '',
  });

  final String name;
  final String gstin;
  final String stateCode;
  final String phone;
  final String email;
  final String address;
  final String pan;
  final String businessType;
  final String upiId;
  final String bankName;
  final String accountNo;
  final String ifsc;
  final String accountHolder;
  final String terms;
  final String signatory;
  final bool showUpiQr;
  final bool showBankDetails;

  /// Signature picture as base64, set in Settings > Invoice. Stored under
  /// `invoice.signature`, so it is not part of [toMap].
  final String signatureImage;

  /// Company logo as base64 PNG or JPEG, set in Settings > Invoices. Stored
  /// under `invoice.logo`, so it is not part of [toMap] either.
  final String logoImage;

  bool get isSetUp => name.trim().isNotEmpty && stateCode.isNotEmpty;
  bool get isGstRegistered => gstin.trim().isNotEmpty;
  bool get hasBankDetails => accountNo.trim().isNotEmpty;

  static const _p = 'business.';

  Map<String, String> toMap() => {
        '${_p}name': name,
        '${_p}gstin': gstin,
        '${_p}stateCode': stateCode,
        '${_p}phone': phone,
        '${_p}email': email,
        '${_p}address': address,
        '${_p}pan': pan,
        '${_p}businessType': businessType,
        '${_p}upiId': upiId,
        '${_p}bankName': bankName,
        '${_p}accountNo': accountNo,
        '${_p}ifsc': ifsc,
        '${_p}accountHolder': accountHolder,
        '${_p}terms': terms,
        '${_p}signatory': signatory,
        '${_p}showUpiQr': showUpiQr ? '1' : '0',
        '${_p}showBankDetails': showBankDetails ? '1' : '0',
      };

  factory BusinessProfile.fromMap(Map<String, String> m) {
    String g(String k, [String d = '']) => m['$_p$k'] ?? d;
    const defaults = BusinessProfile();
    return BusinessProfile(
      name: g('name'),
      gstin: g('gstin'),
      stateCode: g('stateCode'),
      phone: g('phone'),
      email: g('email'),
      address: g('address'),
      pan: g('pan'),
      businessType: g('businessType'),
      upiId: g('upiId'),
      bankName: g('bankName'),
      accountNo: g('accountNo'),
      ifsc: g('ifsc'),
      accountHolder: g('accountHolder'),
      terms: g('terms', defaults.terms),
      signatory: g('signatory'),
      showUpiQr: g('showUpiQr', '1') == '1',
      showBankDetails: g('showBankDetails', '1') == '1',
      signatureImage: m['invoice.signature'] ?? '',
      logoImage: m['invoice.logo'] ?? '',
    );
  }

  BusinessProfile copyWith({
    String? name,
    String? gstin,
    String? stateCode,
    String? phone,
    String? email,
    String? address,
    String? pan,
    String? businessType,
    String? upiId,
    String? bankName,
    String? accountNo,
    String? ifsc,
    String? accountHolder,
    String? terms,
    String? signatory,
    bool? showUpiQr,
    bool? showBankDetails,
    String? signatureImage,
    String? logoImage,
  }) =>
      BusinessProfile(
        name: name ?? this.name,
        gstin: gstin ?? this.gstin,
        stateCode: stateCode ?? this.stateCode,
        phone: phone ?? this.phone,
        email: email ?? this.email,
        address: address ?? this.address,
        pan: pan ?? this.pan,
        businessType: businessType ?? this.businessType,
        upiId: upiId ?? this.upiId,
        bankName: bankName ?? this.bankName,
        accountNo: accountNo ?? this.accountNo,
        ifsc: ifsc ?? this.ifsc,
        accountHolder: accountHolder ?? this.accountHolder,
        terms: terms ?? this.terms,
        signatory: signatory ?? this.signatory,
        showUpiQr: showUpiQr ?? this.showUpiQr,
        showBankDetails: showBankDetails ?? this.showBankDetails,
        signatureImage: signatureImage ?? this.signatureImage,
        logoImage: logoImage ?? this.logoImage,
      );
}

/// App preferences stored next to the business profile.
class AppPrefs {
  const AppPrefs({
    this.themeMode = 'system',
    this.prefixes = const {},
    this.roundOff = true,
    this.lowStockWarning = true,
    this.creditDays = 0,
  });

  final String themeMode;
  final Map<TxnType, String> prefixes;
  final bool roundOff;
  final bool lowStockWarning;

  /// Days customers get to pay when they have no term of their own; 0 for
  /// no due date.
  final int creditDays;

  String prefixFor(TxnType t) => prefixes[t] ?? t.defaultPrefix;

  factory AppPrefs.fromMap(Map<String, String> m) => AppPrefs(
        themeMode: m['app.theme'] ?? 'system',
        roundOff: (m['app.roundOff'] ?? '1') == '1',
        lowStockWarning: (m['app.lowStockWarning'] ?? '1') == '1',
        creditDays: int.tryParse(m['app.creditDays'] ?? '') ?? 0,
        prefixes: {
          for (final t in TxnType.values)
            if (m['prefix.${t.name}'] != null) t: m['prefix.${t.name}']!,
        },
      );
}

/// Usual times customers get to pay, in days.
const creditDayChoices = [0, 7, 15, 30, 45, 60];

String creditDaysLabel(int days) => days <= 0 ? 'No due date' : 'Due $days days after the invoice date';

class SettingsRepo {
  SettingsRepo(this.db);
  final AppDatabase db;

  Future<Map<String, String>> all() async {
    final rows = await db.select(db.appSettings).get();
    return {for (final r in rows) r.key: r.value};
  }

  Future<void> setMany(Map<String, String> values) async {
    await db.batch((b) {
      for (final e in values.entries) {
        b.insert(
          db.appSettings,
          AppSettingsCompanion.insert(key: e.key, value: e.value),
          mode: InsertMode.insertOrReplace,
        );
      }
    });
  }

  Future<void> set(String key, String value) => setMany({key: value});

  Future<BusinessProfile> business() async => BusinessProfile.fromMap(await all());

  Future<void> saveBusiness(BusinessProfile p) => setMany(p.toMap());
}
