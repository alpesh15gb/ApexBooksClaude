// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'db.dart';

// ignore_for_file: type=lint
class $PartiesTable extends Parties with TableInfo<$PartiesTable, Party> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PartiesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _partyTypeMeta = const VerificationMeta(
    'partyType',
  );
  @override
  late final GeneratedColumn<String> partyType = GeneratedColumn<String>(
    'party_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('customer'),
  );
  static const VerificationMeta _phoneMeta = const VerificationMeta('phone');
  @override
  late final GeneratedColumn<String> phone = GeneratedColumn<String>(
    'phone',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _emailMeta = const VerificationMeta('email');
  @override
  late final GeneratedColumn<String> email = GeneratedColumn<String>(
    'email',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _gstinMeta = const VerificationMeta('gstin');
  @override
  late final GeneratedColumn<String> gstin = GeneratedColumn<String>(
    'gstin',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _stateCodeMeta = const VerificationMeta(
    'stateCode',
  );
  @override
  late final GeneratedColumn<String> stateCode = GeneratedColumn<String>(
    'state_code',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _billingAddressMeta = const VerificationMeta(
    'billingAddress',
  );
  @override
  late final GeneratedColumn<String> billingAddress = GeneratedColumn<String>(
    'billing_address',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _shippingAddressMeta = const VerificationMeta(
    'shippingAddress',
  );
  @override
  late final GeneratedColumn<String> shippingAddress = GeneratedColumn<String>(
    'shipping_address',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _openingBalanceMeta = const VerificationMeta(
    'openingBalance',
  );
  @override
  late final GeneratedColumn<double> openingBalance = GeneratedColumn<double>(
    'opening_balance',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _openingDateMeta = const VerificationMeta(
    'openingDate',
  );
  @override
  late final GeneratedColumn<DateTime> openingDate = GeneratedColumn<DateTime>(
    'opening_date',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  static const VerificationMeta _creditLimitMeta = const VerificationMeta(
    'creditLimit',
  );
  @override
  late final GeneratedColumn<double> creditLimit = GeneratedColumn<double>(
    'credit_limit',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _creditDaysMeta = const VerificationMeta(
    'creditDays',
  );
  @override
  late final GeneratedColumn<int> creditDays = GeneratedColumn<int>(
    'credit_days',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _isActiveMeta = const VerificationMeta(
    'isActive',
  );
  @override
  late final GeneratedColumn<bool> isActive = GeneratedColumn<bool>(
    'is_active',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_active" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    partyType,
    phone,
    email,
    gstin,
    stateCode,
    billingAddress,
    shippingAddress,
    openingBalance,
    openingDate,
    creditLimit,
    creditDays,
    isActive,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'parties';
  @override
  VerificationContext validateIntegrity(
    Insertable<Party> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('party_type')) {
      context.handle(
        _partyTypeMeta,
        partyType.isAcceptableOrUnknown(data['party_type']!, _partyTypeMeta),
      );
    }
    if (data.containsKey('phone')) {
      context.handle(
        _phoneMeta,
        phone.isAcceptableOrUnknown(data['phone']!, _phoneMeta),
      );
    }
    if (data.containsKey('email')) {
      context.handle(
        _emailMeta,
        email.isAcceptableOrUnknown(data['email']!, _emailMeta),
      );
    }
    if (data.containsKey('gstin')) {
      context.handle(
        _gstinMeta,
        gstin.isAcceptableOrUnknown(data['gstin']!, _gstinMeta),
      );
    }
    if (data.containsKey('state_code')) {
      context.handle(
        _stateCodeMeta,
        stateCode.isAcceptableOrUnknown(data['state_code']!, _stateCodeMeta),
      );
    }
    if (data.containsKey('billing_address')) {
      context.handle(
        _billingAddressMeta,
        billingAddress.isAcceptableOrUnknown(
          data['billing_address']!,
          _billingAddressMeta,
        ),
      );
    }
    if (data.containsKey('shipping_address')) {
      context.handle(
        _shippingAddressMeta,
        shippingAddress.isAcceptableOrUnknown(
          data['shipping_address']!,
          _shippingAddressMeta,
        ),
      );
    }
    if (data.containsKey('opening_balance')) {
      context.handle(
        _openingBalanceMeta,
        openingBalance.isAcceptableOrUnknown(
          data['opening_balance']!,
          _openingBalanceMeta,
        ),
      );
    }
    if (data.containsKey('opening_date')) {
      context.handle(
        _openingDateMeta,
        openingDate.isAcceptableOrUnknown(
          data['opening_date']!,
          _openingDateMeta,
        ),
      );
    }
    if (data.containsKey('credit_limit')) {
      context.handle(
        _creditLimitMeta,
        creditLimit.isAcceptableOrUnknown(
          data['credit_limit']!,
          _creditLimitMeta,
        ),
      );
    }
    if (data.containsKey('credit_days')) {
      context.handle(
        _creditDaysMeta,
        creditDays.isAcceptableOrUnknown(data['credit_days']!, _creditDaysMeta),
      );
    }
    if (data.containsKey('is_active')) {
      context.handle(
        _isActiveMeta,
        isActive.isAcceptableOrUnknown(data['is_active']!, _isActiveMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Party map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Party(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      partyType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}party_type'],
      )!,
      phone: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}phone'],
      )!,
      email: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}email'],
      )!,
      gstin: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}gstin'],
      )!,
      stateCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}state_code'],
      )!,
      billingAddress: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}billing_address'],
      )!,
      shippingAddress: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}shipping_address'],
      )!,
      openingBalance: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}opening_balance'],
      )!,
      openingDate: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}opening_date'],
      )!,
      creditLimit: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}credit_limit'],
      )!,
      creditDays: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}credit_days'],
      )!,
      isActive: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_active'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $PartiesTable createAlias(String alias) {
    return $PartiesTable(attachedDatabase, alias);
  }
}

class Party extends DataClass implements Insertable<Party> {
  final int id;
  final String name;

  /// customer, supplier or both
  final String partyType;
  final String phone;
  final String email;
  final String gstin;
  final String stateCode;
  final String billingAddress;
  final String shippingAddress;

  /// Positive: party owes us (to receive). Negative: we owe them (to pay).
  final double openingBalance;
  final DateTime openingDate;
  final double creditLimit;

  /// Days to pay. 0 uses the usual term from Settings, and [dueOnReceipt]
  /// means due the same day. 0 has always worked that way, so books from
  /// before the choice existed keep their due dates.
  final int creditDays;
  final bool isActive;
  final DateTime createdAt;
  const Party({
    required this.id,
    required this.name,
    required this.partyType,
    required this.phone,
    required this.email,
    required this.gstin,
    required this.stateCode,
    required this.billingAddress,
    required this.shippingAddress,
    required this.openingBalance,
    required this.openingDate,
    required this.creditLimit,
    required this.creditDays,
    required this.isActive,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    map['party_type'] = Variable<String>(partyType);
    map['phone'] = Variable<String>(phone);
    map['email'] = Variable<String>(email);
    map['gstin'] = Variable<String>(gstin);
    map['state_code'] = Variable<String>(stateCode);
    map['billing_address'] = Variable<String>(billingAddress);
    map['shipping_address'] = Variable<String>(shippingAddress);
    map['opening_balance'] = Variable<double>(openingBalance);
    map['opening_date'] = Variable<DateTime>(openingDate);
    map['credit_limit'] = Variable<double>(creditLimit);
    map['credit_days'] = Variable<int>(creditDays);
    map['is_active'] = Variable<bool>(isActive);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  PartiesCompanion toCompanion(bool nullToAbsent) {
    return PartiesCompanion(
      id: Value(id),
      name: Value(name),
      partyType: Value(partyType),
      phone: Value(phone),
      email: Value(email),
      gstin: Value(gstin),
      stateCode: Value(stateCode),
      billingAddress: Value(billingAddress),
      shippingAddress: Value(shippingAddress),
      openingBalance: Value(openingBalance),
      openingDate: Value(openingDate),
      creditLimit: Value(creditLimit),
      creditDays: Value(creditDays),
      isActive: Value(isActive),
      createdAt: Value(createdAt),
    );
  }

  factory Party.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Party(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      partyType: serializer.fromJson<String>(json['partyType']),
      phone: serializer.fromJson<String>(json['phone']),
      email: serializer.fromJson<String>(json['email']),
      gstin: serializer.fromJson<String>(json['gstin']),
      stateCode: serializer.fromJson<String>(json['stateCode']),
      billingAddress: serializer.fromJson<String>(json['billingAddress']),
      shippingAddress: serializer.fromJson<String>(json['shippingAddress']),
      openingBalance: serializer.fromJson<double>(json['openingBalance']),
      openingDate: serializer.fromJson<DateTime>(json['openingDate']),
      creditLimit: serializer.fromJson<double>(json['creditLimit']),
      creditDays: serializer.fromJson<int>(json['creditDays']),
      isActive: serializer.fromJson<bool>(json['isActive']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'partyType': serializer.toJson<String>(partyType),
      'phone': serializer.toJson<String>(phone),
      'email': serializer.toJson<String>(email),
      'gstin': serializer.toJson<String>(gstin),
      'stateCode': serializer.toJson<String>(stateCode),
      'billingAddress': serializer.toJson<String>(billingAddress),
      'shippingAddress': serializer.toJson<String>(shippingAddress),
      'openingBalance': serializer.toJson<double>(openingBalance),
      'openingDate': serializer.toJson<DateTime>(openingDate),
      'creditLimit': serializer.toJson<double>(creditLimit),
      'creditDays': serializer.toJson<int>(creditDays),
      'isActive': serializer.toJson<bool>(isActive),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  Party copyWith({
    int? id,
    String? name,
    String? partyType,
    String? phone,
    String? email,
    String? gstin,
    String? stateCode,
    String? billingAddress,
    String? shippingAddress,
    double? openingBalance,
    DateTime? openingDate,
    double? creditLimit,
    int? creditDays,
    bool? isActive,
    DateTime? createdAt,
  }) => Party(
    id: id ?? this.id,
    name: name ?? this.name,
    partyType: partyType ?? this.partyType,
    phone: phone ?? this.phone,
    email: email ?? this.email,
    gstin: gstin ?? this.gstin,
    stateCode: stateCode ?? this.stateCode,
    billingAddress: billingAddress ?? this.billingAddress,
    shippingAddress: shippingAddress ?? this.shippingAddress,
    openingBalance: openingBalance ?? this.openingBalance,
    openingDate: openingDate ?? this.openingDate,
    creditLimit: creditLimit ?? this.creditLimit,
    creditDays: creditDays ?? this.creditDays,
    isActive: isActive ?? this.isActive,
    createdAt: createdAt ?? this.createdAt,
  );
  Party copyWithCompanion(PartiesCompanion data) {
    return Party(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      partyType: data.partyType.present ? data.partyType.value : this.partyType,
      phone: data.phone.present ? data.phone.value : this.phone,
      email: data.email.present ? data.email.value : this.email,
      gstin: data.gstin.present ? data.gstin.value : this.gstin,
      stateCode: data.stateCode.present ? data.stateCode.value : this.stateCode,
      billingAddress: data.billingAddress.present
          ? data.billingAddress.value
          : this.billingAddress,
      shippingAddress: data.shippingAddress.present
          ? data.shippingAddress.value
          : this.shippingAddress,
      openingBalance: data.openingBalance.present
          ? data.openingBalance.value
          : this.openingBalance,
      openingDate: data.openingDate.present
          ? data.openingDate.value
          : this.openingDate,
      creditLimit: data.creditLimit.present
          ? data.creditLimit.value
          : this.creditLimit,
      creditDays: data.creditDays.present
          ? data.creditDays.value
          : this.creditDays,
      isActive: data.isActive.present ? data.isActive.value : this.isActive,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Party(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('partyType: $partyType, ')
          ..write('phone: $phone, ')
          ..write('email: $email, ')
          ..write('gstin: $gstin, ')
          ..write('stateCode: $stateCode, ')
          ..write('billingAddress: $billingAddress, ')
          ..write('shippingAddress: $shippingAddress, ')
          ..write('openingBalance: $openingBalance, ')
          ..write('openingDate: $openingDate, ')
          ..write('creditLimit: $creditLimit, ')
          ..write('creditDays: $creditDays, ')
          ..write('isActive: $isActive, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    partyType,
    phone,
    email,
    gstin,
    stateCode,
    billingAddress,
    shippingAddress,
    openingBalance,
    openingDate,
    creditLimit,
    creditDays,
    isActive,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Party &&
          other.id == this.id &&
          other.name == this.name &&
          other.partyType == this.partyType &&
          other.phone == this.phone &&
          other.email == this.email &&
          other.gstin == this.gstin &&
          other.stateCode == this.stateCode &&
          other.billingAddress == this.billingAddress &&
          other.shippingAddress == this.shippingAddress &&
          other.openingBalance == this.openingBalance &&
          other.openingDate == this.openingDate &&
          other.creditLimit == this.creditLimit &&
          other.creditDays == this.creditDays &&
          other.isActive == this.isActive &&
          other.createdAt == this.createdAt);
}

class PartiesCompanion extends UpdateCompanion<Party> {
  final Value<int> id;
  final Value<String> name;
  final Value<String> partyType;
  final Value<String> phone;
  final Value<String> email;
  final Value<String> gstin;
  final Value<String> stateCode;
  final Value<String> billingAddress;
  final Value<String> shippingAddress;
  final Value<double> openingBalance;
  final Value<DateTime> openingDate;
  final Value<double> creditLimit;
  final Value<int> creditDays;
  final Value<bool> isActive;
  final Value<DateTime> createdAt;
  const PartiesCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.partyType = const Value.absent(),
    this.phone = const Value.absent(),
    this.email = const Value.absent(),
    this.gstin = const Value.absent(),
    this.stateCode = const Value.absent(),
    this.billingAddress = const Value.absent(),
    this.shippingAddress = const Value.absent(),
    this.openingBalance = const Value.absent(),
    this.openingDate = const Value.absent(),
    this.creditLimit = const Value.absent(),
    this.creditDays = const Value.absent(),
    this.isActive = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  PartiesCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.partyType = const Value.absent(),
    this.phone = const Value.absent(),
    this.email = const Value.absent(),
    this.gstin = const Value.absent(),
    this.stateCode = const Value.absent(),
    this.billingAddress = const Value.absent(),
    this.shippingAddress = const Value.absent(),
    this.openingBalance = const Value.absent(),
    this.openingDate = const Value.absent(),
    this.creditLimit = const Value.absent(),
    this.creditDays = const Value.absent(),
    this.isActive = const Value.absent(),
    this.createdAt = const Value.absent(),
  }) : name = Value(name);
  static Insertable<Party> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<String>? partyType,
    Expression<String>? phone,
    Expression<String>? email,
    Expression<String>? gstin,
    Expression<String>? stateCode,
    Expression<String>? billingAddress,
    Expression<String>? shippingAddress,
    Expression<double>? openingBalance,
    Expression<DateTime>? openingDate,
    Expression<double>? creditLimit,
    Expression<int>? creditDays,
    Expression<bool>? isActive,
    Expression<DateTime>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (partyType != null) 'party_type': partyType,
      if (phone != null) 'phone': phone,
      if (email != null) 'email': email,
      if (gstin != null) 'gstin': gstin,
      if (stateCode != null) 'state_code': stateCode,
      if (billingAddress != null) 'billing_address': billingAddress,
      if (shippingAddress != null) 'shipping_address': shippingAddress,
      if (openingBalance != null) 'opening_balance': openingBalance,
      if (openingDate != null) 'opening_date': openingDate,
      if (creditLimit != null) 'credit_limit': creditLimit,
      if (creditDays != null) 'credit_days': creditDays,
      if (isActive != null) 'is_active': isActive,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  PartiesCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<String>? partyType,
    Value<String>? phone,
    Value<String>? email,
    Value<String>? gstin,
    Value<String>? stateCode,
    Value<String>? billingAddress,
    Value<String>? shippingAddress,
    Value<double>? openingBalance,
    Value<DateTime>? openingDate,
    Value<double>? creditLimit,
    Value<int>? creditDays,
    Value<bool>? isActive,
    Value<DateTime>? createdAt,
  }) {
    return PartiesCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      partyType: partyType ?? this.partyType,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      gstin: gstin ?? this.gstin,
      stateCode: stateCode ?? this.stateCode,
      billingAddress: billingAddress ?? this.billingAddress,
      shippingAddress: shippingAddress ?? this.shippingAddress,
      openingBalance: openingBalance ?? this.openingBalance,
      openingDate: openingDate ?? this.openingDate,
      creditLimit: creditLimit ?? this.creditLimit,
      creditDays: creditDays ?? this.creditDays,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (partyType.present) {
      map['party_type'] = Variable<String>(partyType.value);
    }
    if (phone.present) {
      map['phone'] = Variable<String>(phone.value);
    }
    if (email.present) {
      map['email'] = Variable<String>(email.value);
    }
    if (gstin.present) {
      map['gstin'] = Variable<String>(gstin.value);
    }
    if (stateCode.present) {
      map['state_code'] = Variable<String>(stateCode.value);
    }
    if (billingAddress.present) {
      map['billing_address'] = Variable<String>(billingAddress.value);
    }
    if (shippingAddress.present) {
      map['shipping_address'] = Variable<String>(shippingAddress.value);
    }
    if (openingBalance.present) {
      map['opening_balance'] = Variable<double>(openingBalance.value);
    }
    if (openingDate.present) {
      map['opening_date'] = Variable<DateTime>(openingDate.value);
    }
    if (creditLimit.present) {
      map['credit_limit'] = Variable<double>(creditLimit.value);
    }
    if (creditDays.present) {
      map['credit_days'] = Variable<int>(creditDays.value);
    }
    if (isActive.present) {
      map['is_active'] = Variable<bool>(isActive.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PartiesCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('partyType: $partyType, ')
          ..write('phone: $phone, ')
          ..write('email: $email, ')
          ..write('gstin: $gstin, ')
          ..write('stateCode: $stateCode, ')
          ..write('billingAddress: $billingAddress, ')
          ..write('shippingAddress: $shippingAddress, ')
          ..write('openingBalance: $openingBalance, ')
          ..write('openingDate: $openingDate, ')
          ..write('creditLimit: $creditLimit, ')
          ..write('creditDays: $creditDays, ')
          ..write('isActive: $isActive, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $ItemsTable extends Items with TableInfo<$ItemsTable, Item> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _itemTypeMeta = const VerificationMeta(
    'itemType',
  );
  @override
  late final GeneratedColumn<String> itemType = GeneratedColumn<String>(
    'item_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('product'),
  );
  static const VerificationMeta _codeMeta = const VerificationMeta('code');
  @override
  late final GeneratedColumn<String> code = GeneratedColumn<String>(
    'code',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _hsnMeta = const VerificationMeta('hsn');
  @override
  late final GeneratedColumn<String> hsn = GeneratedColumn<String>(
    'hsn',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _unitMeta = const VerificationMeta('unit');
  @override
  late final GeneratedColumn<String> unit = GeneratedColumn<String>(
    'unit',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('PCS'),
  );
  static const VerificationMeta _secondUnitMeta = const VerificationMeta(
    'secondUnit',
  );
  @override
  late final GeneratedColumn<String> secondUnit = GeneratedColumn<String>(
    'second_unit',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _secondUnitSizeMeta = const VerificationMeta(
    'secondUnitSize',
  );
  @override
  late final GeneratedColumn<double> secondUnitSize = GeneratedColumn<double>(
    'second_unit_size',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _categoryMeta = const VerificationMeta(
    'category',
  );
  @override
  late final GeneratedColumn<String> category = GeneratedColumn<String>(
    'category',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _salePriceMeta = const VerificationMeta(
    'salePrice',
  );
  @override
  late final GeneratedColumn<double> salePrice = GeneratedColumn<double>(
    'sale_price',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _salePriceInclTaxMeta = const VerificationMeta(
    'salePriceInclTax',
  );
  @override
  late final GeneratedColumn<bool> salePriceInclTax = GeneratedColumn<bool>(
    'sale_price_incl_tax',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("sale_price_incl_tax" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _purchasePriceMeta = const VerificationMeta(
    'purchasePrice',
  );
  @override
  late final GeneratedColumn<double> purchasePrice = GeneratedColumn<double>(
    'purchase_price',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _purchasePriceInclTaxMeta =
      const VerificationMeta('purchasePriceInclTax');
  @override
  late final GeneratedColumn<bool> purchasePriceInclTax = GeneratedColumn<bool>(
    'purchase_price_incl_tax',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("purchase_price_incl_tax" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _mrpMeta = const VerificationMeta('mrp');
  @override
  late final GeneratedColumn<double> mrp = GeneratedColumn<double>(
    'mrp',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _taxRateMeta = const VerificationMeta(
    'taxRate',
  );
  @override
  late final GeneratedColumn<double> taxRate = GeneratedColumn<double>(
    'tax_rate',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _openingStockMeta = const VerificationMeta(
    'openingStock',
  );
  @override
  late final GeneratedColumn<double> openingStock = GeneratedColumn<double>(
    'opening_stock',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _openingCostMeta = const VerificationMeta(
    'openingCost',
  );
  @override
  late final GeneratedColumn<double> openingCost = GeneratedColumn<double>(
    'opening_cost',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lowStockAlertMeta = const VerificationMeta(
    'lowStockAlert',
  );
  @override
  late final GeneratedColumn<double> lowStockAlert = GeneratedColumn<double>(
    'low_stock_alert',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _descriptionMeta = const VerificationMeta(
    'description',
  );
  @override
  late final GeneratedColumn<String> description = GeneratedColumn<String>(
    'description',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _isActiveMeta = const VerificationMeta(
    'isActive',
  );
  @override
  late final GeneratedColumn<bool> isActive = GeneratedColumn<bool>(
    'is_active',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_active" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    itemType,
    code,
    hsn,
    unit,
    secondUnit,
    secondUnitSize,
    category,
    salePrice,
    salePriceInclTax,
    purchasePrice,
    purchasePriceInclTax,
    mrp,
    taxRate,
    openingStock,
    openingCost,
    lowStockAlert,
    description,
    isActive,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'items';
  @override
  VerificationContext validateIntegrity(
    Insertable<Item> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('item_type')) {
      context.handle(
        _itemTypeMeta,
        itemType.isAcceptableOrUnknown(data['item_type']!, _itemTypeMeta),
      );
    }
    if (data.containsKey('code')) {
      context.handle(
        _codeMeta,
        code.isAcceptableOrUnknown(data['code']!, _codeMeta),
      );
    }
    if (data.containsKey('hsn')) {
      context.handle(
        _hsnMeta,
        hsn.isAcceptableOrUnknown(data['hsn']!, _hsnMeta),
      );
    }
    if (data.containsKey('unit')) {
      context.handle(
        _unitMeta,
        unit.isAcceptableOrUnknown(data['unit']!, _unitMeta),
      );
    }
    if (data.containsKey('second_unit')) {
      context.handle(
        _secondUnitMeta,
        secondUnit.isAcceptableOrUnknown(data['second_unit']!, _secondUnitMeta),
      );
    }
    if (data.containsKey('second_unit_size')) {
      context.handle(
        _secondUnitSizeMeta,
        secondUnitSize.isAcceptableOrUnknown(
          data['second_unit_size']!,
          _secondUnitSizeMeta,
        ),
      );
    }
    if (data.containsKey('category')) {
      context.handle(
        _categoryMeta,
        category.isAcceptableOrUnknown(data['category']!, _categoryMeta),
      );
    }
    if (data.containsKey('sale_price')) {
      context.handle(
        _salePriceMeta,
        salePrice.isAcceptableOrUnknown(data['sale_price']!, _salePriceMeta),
      );
    }
    if (data.containsKey('sale_price_incl_tax')) {
      context.handle(
        _salePriceInclTaxMeta,
        salePriceInclTax.isAcceptableOrUnknown(
          data['sale_price_incl_tax']!,
          _salePriceInclTaxMeta,
        ),
      );
    }
    if (data.containsKey('purchase_price')) {
      context.handle(
        _purchasePriceMeta,
        purchasePrice.isAcceptableOrUnknown(
          data['purchase_price']!,
          _purchasePriceMeta,
        ),
      );
    }
    if (data.containsKey('purchase_price_incl_tax')) {
      context.handle(
        _purchasePriceInclTaxMeta,
        purchasePriceInclTax.isAcceptableOrUnknown(
          data['purchase_price_incl_tax']!,
          _purchasePriceInclTaxMeta,
        ),
      );
    }
    if (data.containsKey('mrp')) {
      context.handle(
        _mrpMeta,
        mrp.isAcceptableOrUnknown(data['mrp']!, _mrpMeta),
      );
    }
    if (data.containsKey('tax_rate')) {
      context.handle(
        _taxRateMeta,
        taxRate.isAcceptableOrUnknown(data['tax_rate']!, _taxRateMeta),
      );
    }
    if (data.containsKey('opening_stock')) {
      context.handle(
        _openingStockMeta,
        openingStock.isAcceptableOrUnknown(
          data['opening_stock']!,
          _openingStockMeta,
        ),
      );
    }
    if (data.containsKey('opening_cost')) {
      context.handle(
        _openingCostMeta,
        openingCost.isAcceptableOrUnknown(
          data['opening_cost']!,
          _openingCostMeta,
        ),
      );
    }
    if (data.containsKey('low_stock_alert')) {
      context.handle(
        _lowStockAlertMeta,
        lowStockAlert.isAcceptableOrUnknown(
          data['low_stock_alert']!,
          _lowStockAlertMeta,
        ),
      );
    }
    if (data.containsKey('description')) {
      context.handle(
        _descriptionMeta,
        description.isAcceptableOrUnknown(
          data['description']!,
          _descriptionMeta,
        ),
      );
    }
    if (data.containsKey('is_active')) {
      context.handle(
        _isActiveMeta,
        isActive.isAcceptableOrUnknown(data['is_active']!, _isActiveMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Item map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Item(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      itemType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}item_type'],
      )!,
      code: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}code'],
      )!,
      hsn: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hsn'],
      )!,
      unit: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}unit'],
      )!,
      secondUnit: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}second_unit'],
      )!,
      secondUnitSize: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}second_unit_size'],
      )!,
      category: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}category'],
      )!,
      salePrice: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}sale_price'],
      )!,
      salePriceInclTax: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}sale_price_incl_tax'],
      )!,
      purchasePrice: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}purchase_price'],
      )!,
      purchasePriceInclTax: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}purchase_price_incl_tax'],
      )!,
      mrp: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}mrp'],
      )!,
      taxRate: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}tax_rate'],
      )!,
      openingStock: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}opening_stock'],
      )!,
      openingCost: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}opening_cost'],
      ),
      lowStockAlert: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}low_stock_alert'],
      )!,
      description: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}description'],
      )!,
      isActive: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_active'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $ItemsTable createAlias(String alias) {
    return $ItemsTable(attachedDatabase, alias);
  }
}

class Item extends DataClass implements Insertable<Item> {
  final int id;
  final String name;

  /// product or service
  final String itemType;
  final String code;
  final String hsn;
  final String unit;

  /// A bigger unit the item is also bought or sold in, and how many of
  /// [unit] are in one: BOX and 12. Empty and 0 without one.
  final String secondUnit;
  final double secondUnitSize;
  final String category;
  final double salePrice;
  final bool salePriceInclTax;
  final double purchasePrice;
  final bool purchasePriceInclTax;
  final double mrp;
  final double taxRate;
  final double openingStock;

  /// What one unit of the opening stock cost. Kept when the purchase price
  /// changes; null until then, when the purchase price is the cost.
  final double? openingCost;
  final double lowStockAlert;
  final String description;
  final bool isActive;
  final DateTime createdAt;
  const Item({
    required this.id,
    required this.name,
    required this.itemType,
    required this.code,
    required this.hsn,
    required this.unit,
    required this.secondUnit,
    required this.secondUnitSize,
    required this.category,
    required this.salePrice,
    required this.salePriceInclTax,
    required this.purchasePrice,
    required this.purchasePriceInclTax,
    required this.mrp,
    required this.taxRate,
    required this.openingStock,
    this.openingCost,
    required this.lowStockAlert,
    required this.description,
    required this.isActive,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    map['item_type'] = Variable<String>(itemType);
    map['code'] = Variable<String>(code);
    map['hsn'] = Variable<String>(hsn);
    map['unit'] = Variable<String>(unit);
    map['second_unit'] = Variable<String>(secondUnit);
    map['second_unit_size'] = Variable<double>(secondUnitSize);
    map['category'] = Variable<String>(category);
    map['sale_price'] = Variable<double>(salePrice);
    map['sale_price_incl_tax'] = Variable<bool>(salePriceInclTax);
    map['purchase_price'] = Variable<double>(purchasePrice);
    map['purchase_price_incl_tax'] = Variable<bool>(purchasePriceInclTax);
    map['mrp'] = Variable<double>(mrp);
    map['tax_rate'] = Variable<double>(taxRate);
    map['opening_stock'] = Variable<double>(openingStock);
    if (!nullToAbsent || openingCost != null) {
      map['opening_cost'] = Variable<double>(openingCost);
    }
    map['low_stock_alert'] = Variable<double>(lowStockAlert);
    map['description'] = Variable<String>(description);
    map['is_active'] = Variable<bool>(isActive);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  ItemsCompanion toCompanion(bool nullToAbsent) {
    return ItemsCompanion(
      id: Value(id),
      name: Value(name),
      itemType: Value(itemType),
      code: Value(code),
      hsn: Value(hsn),
      unit: Value(unit),
      secondUnit: Value(secondUnit),
      secondUnitSize: Value(secondUnitSize),
      category: Value(category),
      salePrice: Value(salePrice),
      salePriceInclTax: Value(salePriceInclTax),
      purchasePrice: Value(purchasePrice),
      purchasePriceInclTax: Value(purchasePriceInclTax),
      mrp: Value(mrp),
      taxRate: Value(taxRate),
      openingStock: Value(openingStock),
      openingCost: openingCost == null && nullToAbsent
          ? const Value.absent()
          : Value(openingCost),
      lowStockAlert: Value(lowStockAlert),
      description: Value(description),
      isActive: Value(isActive),
      createdAt: Value(createdAt),
    );
  }

  factory Item.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Item(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      itemType: serializer.fromJson<String>(json['itemType']),
      code: serializer.fromJson<String>(json['code']),
      hsn: serializer.fromJson<String>(json['hsn']),
      unit: serializer.fromJson<String>(json['unit']),
      secondUnit: serializer.fromJson<String>(json['secondUnit']),
      secondUnitSize: serializer.fromJson<double>(json['secondUnitSize']),
      category: serializer.fromJson<String>(json['category']),
      salePrice: serializer.fromJson<double>(json['salePrice']),
      salePriceInclTax: serializer.fromJson<bool>(json['salePriceInclTax']),
      purchasePrice: serializer.fromJson<double>(json['purchasePrice']),
      purchasePriceInclTax: serializer.fromJson<bool>(
        json['purchasePriceInclTax'],
      ),
      mrp: serializer.fromJson<double>(json['mrp']),
      taxRate: serializer.fromJson<double>(json['taxRate']),
      openingStock: serializer.fromJson<double>(json['openingStock']),
      openingCost: serializer.fromJson<double?>(json['openingCost']),
      lowStockAlert: serializer.fromJson<double>(json['lowStockAlert']),
      description: serializer.fromJson<String>(json['description']),
      isActive: serializer.fromJson<bool>(json['isActive']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'itemType': serializer.toJson<String>(itemType),
      'code': serializer.toJson<String>(code),
      'hsn': serializer.toJson<String>(hsn),
      'unit': serializer.toJson<String>(unit),
      'secondUnit': serializer.toJson<String>(secondUnit),
      'secondUnitSize': serializer.toJson<double>(secondUnitSize),
      'category': serializer.toJson<String>(category),
      'salePrice': serializer.toJson<double>(salePrice),
      'salePriceInclTax': serializer.toJson<bool>(salePriceInclTax),
      'purchasePrice': serializer.toJson<double>(purchasePrice),
      'purchasePriceInclTax': serializer.toJson<bool>(purchasePriceInclTax),
      'mrp': serializer.toJson<double>(mrp),
      'taxRate': serializer.toJson<double>(taxRate),
      'openingStock': serializer.toJson<double>(openingStock),
      'openingCost': serializer.toJson<double?>(openingCost),
      'lowStockAlert': serializer.toJson<double>(lowStockAlert),
      'description': serializer.toJson<String>(description),
      'isActive': serializer.toJson<bool>(isActive),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  Item copyWith({
    int? id,
    String? name,
    String? itemType,
    String? code,
    String? hsn,
    String? unit,
    String? secondUnit,
    double? secondUnitSize,
    String? category,
    double? salePrice,
    bool? salePriceInclTax,
    double? purchasePrice,
    bool? purchasePriceInclTax,
    double? mrp,
    double? taxRate,
    double? openingStock,
    Value<double?> openingCost = const Value.absent(),
    double? lowStockAlert,
    String? description,
    bool? isActive,
    DateTime? createdAt,
  }) => Item(
    id: id ?? this.id,
    name: name ?? this.name,
    itemType: itemType ?? this.itemType,
    code: code ?? this.code,
    hsn: hsn ?? this.hsn,
    unit: unit ?? this.unit,
    secondUnit: secondUnit ?? this.secondUnit,
    secondUnitSize: secondUnitSize ?? this.secondUnitSize,
    category: category ?? this.category,
    salePrice: salePrice ?? this.salePrice,
    salePriceInclTax: salePriceInclTax ?? this.salePriceInclTax,
    purchasePrice: purchasePrice ?? this.purchasePrice,
    purchasePriceInclTax: purchasePriceInclTax ?? this.purchasePriceInclTax,
    mrp: mrp ?? this.mrp,
    taxRate: taxRate ?? this.taxRate,
    openingStock: openingStock ?? this.openingStock,
    openingCost: openingCost.present ? openingCost.value : this.openingCost,
    lowStockAlert: lowStockAlert ?? this.lowStockAlert,
    description: description ?? this.description,
    isActive: isActive ?? this.isActive,
    createdAt: createdAt ?? this.createdAt,
  );
  Item copyWithCompanion(ItemsCompanion data) {
    return Item(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      itemType: data.itemType.present ? data.itemType.value : this.itemType,
      code: data.code.present ? data.code.value : this.code,
      hsn: data.hsn.present ? data.hsn.value : this.hsn,
      unit: data.unit.present ? data.unit.value : this.unit,
      secondUnit: data.secondUnit.present
          ? data.secondUnit.value
          : this.secondUnit,
      secondUnitSize: data.secondUnitSize.present
          ? data.secondUnitSize.value
          : this.secondUnitSize,
      category: data.category.present ? data.category.value : this.category,
      salePrice: data.salePrice.present ? data.salePrice.value : this.salePrice,
      salePriceInclTax: data.salePriceInclTax.present
          ? data.salePriceInclTax.value
          : this.salePriceInclTax,
      purchasePrice: data.purchasePrice.present
          ? data.purchasePrice.value
          : this.purchasePrice,
      purchasePriceInclTax: data.purchasePriceInclTax.present
          ? data.purchasePriceInclTax.value
          : this.purchasePriceInclTax,
      mrp: data.mrp.present ? data.mrp.value : this.mrp,
      taxRate: data.taxRate.present ? data.taxRate.value : this.taxRate,
      openingStock: data.openingStock.present
          ? data.openingStock.value
          : this.openingStock,
      openingCost: data.openingCost.present
          ? data.openingCost.value
          : this.openingCost,
      lowStockAlert: data.lowStockAlert.present
          ? data.lowStockAlert.value
          : this.lowStockAlert,
      description: data.description.present
          ? data.description.value
          : this.description,
      isActive: data.isActive.present ? data.isActive.value : this.isActive,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Item(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('itemType: $itemType, ')
          ..write('code: $code, ')
          ..write('hsn: $hsn, ')
          ..write('unit: $unit, ')
          ..write('secondUnit: $secondUnit, ')
          ..write('secondUnitSize: $secondUnitSize, ')
          ..write('category: $category, ')
          ..write('salePrice: $salePrice, ')
          ..write('salePriceInclTax: $salePriceInclTax, ')
          ..write('purchasePrice: $purchasePrice, ')
          ..write('purchasePriceInclTax: $purchasePriceInclTax, ')
          ..write('mrp: $mrp, ')
          ..write('taxRate: $taxRate, ')
          ..write('openingStock: $openingStock, ')
          ..write('openingCost: $openingCost, ')
          ..write('lowStockAlert: $lowStockAlert, ')
          ..write('description: $description, ')
          ..write('isActive: $isActive, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    name,
    itemType,
    code,
    hsn,
    unit,
    secondUnit,
    secondUnitSize,
    category,
    salePrice,
    salePriceInclTax,
    purchasePrice,
    purchasePriceInclTax,
    mrp,
    taxRate,
    openingStock,
    openingCost,
    lowStockAlert,
    description,
    isActive,
    createdAt,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Item &&
          other.id == this.id &&
          other.name == this.name &&
          other.itemType == this.itemType &&
          other.code == this.code &&
          other.hsn == this.hsn &&
          other.unit == this.unit &&
          other.secondUnit == this.secondUnit &&
          other.secondUnitSize == this.secondUnitSize &&
          other.category == this.category &&
          other.salePrice == this.salePrice &&
          other.salePriceInclTax == this.salePriceInclTax &&
          other.purchasePrice == this.purchasePrice &&
          other.purchasePriceInclTax == this.purchasePriceInclTax &&
          other.mrp == this.mrp &&
          other.taxRate == this.taxRate &&
          other.openingStock == this.openingStock &&
          other.openingCost == this.openingCost &&
          other.lowStockAlert == this.lowStockAlert &&
          other.description == this.description &&
          other.isActive == this.isActive &&
          other.createdAt == this.createdAt);
}

class ItemsCompanion extends UpdateCompanion<Item> {
  final Value<int> id;
  final Value<String> name;
  final Value<String> itemType;
  final Value<String> code;
  final Value<String> hsn;
  final Value<String> unit;
  final Value<String> secondUnit;
  final Value<double> secondUnitSize;
  final Value<String> category;
  final Value<double> salePrice;
  final Value<bool> salePriceInclTax;
  final Value<double> purchasePrice;
  final Value<bool> purchasePriceInclTax;
  final Value<double> mrp;
  final Value<double> taxRate;
  final Value<double> openingStock;
  final Value<double?> openingCost;
  final Value<double> lowStockAlert;
  final Value<String> description;
  final Value<bool> isActive;
  final Value<DateTime> createdAt;
  const ItemsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.itemType = const Value.absent(),
    this.code = const Value.absent(),
    this.hsn = const Value.absent(),
    this.unit = const Value.absent(),
    this.secondUnit = const Value.absent(),
    this.secondUnitSize = const Value.absent(),
    this.category = const Value.absent(),
    this.salePrice = const Value.absent(),
    this.salePriceInclTax = const Value.absent(),
    this.purchasePrice = const Value.absent(),
    this.purchasePriceInclTax = const Value.absent(),
    this.mrp = const Value.absent(),
    this.taxRate = const Value.absent(),
    this.openingStock = const Value.absent(),
    this.openingCost = const Value.absent(),
    this.lowStockAlert = const Value.absent(),
    this.description = const Value.absent(),
    this.isActive = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  ItemsCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.itemType = const Value.absent(),
    this.code = const Value.absent(),
    this.hsn = const Value.absent(),
    this.unit = const Value.absent(),
    this.secondUnit = const Value.absent(),
    this.secondUnitSize = const Value.absent(),
    this.category = const Value.absent(),
    this.salePrice = const Value.absent(),
    this.salePriceInclTax = const Value.absent(),
    this.purchasePrice = const Value.absent(),
    this.purchasePriceInclTax = const Value.absent(),
    this.mrp = const Value.absent(),
    this.taxRate = const Value.absent(),
    this.openingStock = const Value.absent(),
    this.openingCost = const Value.absent(),
    this.lowStockAlert = const Value.absent(),
    this.description = const Value.absent(),
    this.isActive = const Value.absent(),
    this.createdAt = const Value.absent(),
  }) : name = Value(name);
  static Insertable<Item> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<String>? itemType,
    Expression<String>? code,
    Expression<String>? hsn,
    Expression<String>? unit,
    Expression<String>? secondUnit,
    Expression<double>? secondUnitSize,
    Expression<String>? category,
    Expression<double>? salePrice,
    Expression<bool>? salePriceInclTax,
    Expression<double>? purchasePrice,
    Expression<bool>? purchasePriceInclTax,
    Expression<double>? mrp,
    Expression<double>? taxRate,
    Expression<double>? openingStock,
    Expression<double>? openingCost,
    Expression<double>? lowStockAlert,
    Expression<String>? description,
    Expression<bool>? isActive,
    Expression<DateTime>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (itemType != null) 'item_type': itemType,
      if (code != null) 'code': code,
      if (hsn != null) 'hsn': hsn,
      if (unit != null) 'unit': unit,
      if (secondUnit != null) 'second_unit': secondUnit,
      if (secondUnitSize != null) 'second_unit_size': secondUnitSize,
      if (category != null) 'category': category,
      if (salePrice != null) 'sale_price': salePrice,
      if (salePriceInclTax != null) 'sale_price_incl_tax': salePriceInclTax,
      if (purchasePrice != null) 'purchase_price': purchasePrice,
      if (purchasePriceInclTax != null)
        'purchase_price_incl_tax': purchasePriceInclTax,
      if (mrp != null) 'mrp': mrp,
      if (taxRate != null) 'tax_rate': taxRate,
      if (openingStock != null) 'opening_stock': openingStock,
      if (openingCost != null) 'opening_cost': openingCost,
      if (lowStockAlert != null) 'low_stock_alert': lowStockAlert,
      if (description != null) 'description': description,
      if (isActive != null) 'is_active': isActive,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  ItemsCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<String>? itemType,
    Value<String>? code,
    Value<String>? hsn,
    Value<String>? unit,
    Value<String>? secondUnit,
    Value<double>? secondUnitSize,
    Value<String>? category,
    Value<double>? salePrice,
    Value<bool>? salePriceInclTax,
    Value<double>? purchasePrice,
    Value<bool>? purchasePriceInclTax,
    Value<double>? mrp,
    Value<double>? taxRate,
    Value<double>? openingStock,
    Value<double?>? openingCost,
    Value<double>? lowStockAlert,
    Value<String>? description,
    Value<bool>? isActive,
    Value<DateTime>? createdAt,
  }) {
    return ItemsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      itemType: itemType ?? this.itemType,
      code: code ?? this.code,
      hsn: hsn ?? this.hsn,
      unit: unit ?? this.unit,
      secondUnit: secondUnit ?? this.secondUnit,
      secondUnitSize: secondUnitSize ?? this.secondUnitSize,
      category: category ?? this.category,
      salePrice: salePrice ?? this.salePrice,
      salePriceInclTax: salePriceInclTax ?? this.salePriceInclTax,
      purchasePrice: purchasePrice ?? this.purchasePrice,
      purchasePriceInclTax: purchasePriceInclTax ?? this.purchasePriceInclTax,
      mrp: mrp ?? this.mrp,
      taxRate: taxRate ?? this.taxRate,
      openingStock: openingStock ?? this.openingStock,
      openingCost: openingCost ?? this.openingCost,
      lowStockAlert: lowStockAlert ?? this.lowStockAlert,
      description: description ?? this.description,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (itemType.present) {
      map['item_type'] = Variable<String>(itemType.value);
    }
    if (code.present) {
      map['code'] = Variable<String>(code.value);
    }
    if (hsn.present) {
      map['hsn'] = Variable<String>(hsn.value);
    }
    if (unit.present) {
      map['unit'] = Variable<String>(unit.value);
    }
    if (secondUnit.present) {
      map['second_unit'] = Variable<String>(secondUnit.value);
    }
    if (secondUnitSize.present) {
      map['second_unit_size'] = Variable<double>(secondUnitSize.value);
    }
    if (category.present) {
      map['category'] = Variable<String>(category.value);
    }
    if (salePrice.present) {
      map['sale_price'] = Variable<double>(salePrice.value);
    }
    if (salePriceInclTax.present) {
      map['sale_price_incl_tax'] = Variable<bool>(salePriceInclTax.value);
    }
    if (purchasePrice.present) {
      map['purchase_price'] = Variable<double>(purchasePrice.value);
    }
    if (purchasePriceInclTax.present) {
      map['purchase_price_incl_tax'] = Variable<bool>(
        purchasePriceInclTax.value,
      );
    }
    if (mrp.present) {
      map['mrp'] = Variable<double>(mrp.value);
    }
    if (taxRate.present) {
      map['tax_rate'] = Variable<double>(taxRate.value);
    }
    if (openingStock.present) {
      map['opening_stock'] = Variable<double>(openingStock.value);
    }
    if (openingCost.present) {
      map['opening_cost'] = Variable<double>(openingCost.value);
    }
    if (lowStockAlert.present) {
      map['low_stock_alert'] = Variable<double>(lowStockAlert.value);
    }
    if (description.present) {
      map['description'] = Variable<String>(description.value);
    }
    if (isActive.present) {
      map['is_active'] = Variable<bool>(isActive.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ItemsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('itemType: $itemType, ')
          ..write('code: $code, ')
          ..write('hsn: $hsn, ')
          ..write('unit: $unit, ')
          ..write('secondUnit: $secondUnit, ')
          ..write('secondUnitSize: $secondUnitSize, ')
          ..write('category: $category, ')
          ..write('salePrice: $salePrice, ')
          ..write('salePriceInclTax: $salePriceInclTax, ')
          ..write('purchasePrice: $purchasePrice, ')
          ..write('purchasePriceInclTax: $purchasePriceInclTax, ')
          ..write('mrp: $mrp, ')
          ..write('taxRate: $taxRate, ')
          ..write('openingStock: $openingStock, ')
          ..write('openingCost: $openingCost, ')
          ..write('lowStockAlert: $lowStockAlert, ')
          ..write('description: $description, ')
          ..write('isActive: $isActive, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $AccountsTable extends Accounts with TableInfo<$AccountsTable, Account> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AccountsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('bank'),
  );
  static const VerificationMeta _bankNameMeta = const VerificationMeta(
    'bankName',
  );
  @override
  late final GeneratedColumn<String> bankName = GeneratedColumn<String>(
    'bank_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _accountNumberMeta = const VerificationMeta(
    'accountNumber',
  );
  @override
  late final GeneratedColumn<String> accountNumber = GeneratedColumn<String>(
    'account_number',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _ifscMeta = const VerificationMeta('ifsc');
  @override
  late final GeneratedColumn<String> ifsc = GeneratedColumn<String>(
    'ifsc',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _upiIdMeta = const VerificationMeta('upiId');
  @override
  late final GeneratedColumn<String> upiId = GeneratedColumn<String>(
    'upi_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _openingBalanceMeta = const VerificationMeta(
    'openingBalance',
  );
  @override
  late final GeneratedColumn<double> openingBalance = GeneratedColumn<double>(
    'opening_balance',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _isActiveMeta = const VerificationMeta(
    'isActive',
  );
  @override
  late final GeneratedColumn<bool> isActive = GeneratedColumn<bool>(
    'is_active',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_active" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    kind,
    bankName,
    accountNumber,
    ifsc,
    upiId,
    openingBalance,
    isActive,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'accounts';
  @override
  VerificationContext validateIntegrity(
    Insertable<Account> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    }
    if (data.containsKey('bank_name')) {
      context.handle(
        _bankNameMeta,
        bankName.isAcceptableOrUnknown(data['bank_name']!, _bankNameMeta),
      );
    }
    if (data.containsKey('account_number')) {
      context.handle(
        _accountNumberMeta,
        accountNumber.isAcceptableOrUnknown(
          data['account_number']!,
          _accountNumberMeta,
        ),
      );
    }
    if (data.containsKey('ifsc')) {
      context.handle(
        _ifscMeta,
        ifsc.isAcceptableOrUnknown(data['ifsc']!, _ifscMeta),
      );
    }
    if (data.containsKey('upi_id')) {
      context.handle(
        _upiIdMeta,
        upiId.isAcceptableOrUnknown(data['upi_id']!, _upiIdMeta),
      );
    }
    if (data.containsKey('opening_balance')) {
      context.handle(
        _openingBalanceMeta,
        openingBalance.isAcceptableOrUnknown(
          data['opening_balance']!,
          _openingBalanceMeta,
        ),
      );
    }
    if (data.containsKey('is_active')) {
      context.handle(
        _isActiveMeta,
        isActive.isAcceptableOrUnknown(data['is_active']!, _isActiveMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Account map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Account(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      bankName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}bank_name'],
      )!,
      accountNumber: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_number'],
      )!,
      ifsc: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ifsc'],
      )!,
      upiId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}upi_id'],
      )!,
      openingBalance: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}opening_balance'],
      )!,
      isActive: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_active'],
      )!,
    );
  }

  @override
  $AccountsTable createAlias(String alias) {
    return $AccountsTable(attachedDatabase, alias);
  }
}

class Account extends DataClass implements Insertable<Account> {
  final int id;
  final String name;

  /// cash or bank
  final String kind;
  final String bankName;
  final String accountNumber;
  final String ifsc;
  final String upiId;
  final double openingBalance;
  final bool isActive;
  const Account({
    required this.id,
    required this.name,
    required this.kind,
    required this.bankName,
    required this.accountNumber,
    required this.ifsc,
    required this.upiId,
    required this.openingBalance,
    required this.isActive,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    map['kind'] = Variable<String>(kind);
    map['bank_name'] = Variable<String>(bankName);
    map['account_number'] = Variable<String>(accountNumber);
    map['ifsc'] = Variable<String>(ifsc);
    map['upi_id'] = Variable<String>(upiId);
    map['opening_balance'] = Variable<double>(openingBalance);
    map['is_active'] = Variable<bool>(isActive);
    return map;
  }

  AccountsCompanion toCompanion(bool nullToAbsent) {
    return AccountsCompanion(
      id: Value(id),
      name: Value(name),
      kind: Value(kind),
      bankName: Value(bankName),
      accountNumber: Value(accountNumber),
      ifsc: Value(ifsc),
      upiId: Value(upiId),
      openingBalance: Value(openingBalance),
      isActive: Value(isActive),
    );
  }

  factory Account.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Account(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      kind: serializer.fromJson<String>(json['kind']),
      bankName: serializer.fromJson<String>(json['bankName']),
      accountNumber: serializer.fromJson<String>(json['accountNumber']),
      ifsc: serializer.fromJson<String>(json['ifsc']),
      upiId: serializer.fromJson<String>(json['upiId']),
      openingBalance: serializer.fromJson<double>(json['openingBalance']),
      isActive: serializer.fromJson<bool>(json['isActive']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'kind': serializer.toJson<String>(kind),
      'bankName': serializer.toJson<String>(bankName),
      'accountNumber': serializer.toJson<String>(accountNumber),
      'ifsc': serializer.toJson<String>(ifsc),
      'upiId': serializer.toJson<String>(upiId),
      'openingBalance': serializer.toJson<double>(openingBalance),
      'isActive': serializer.toJson<bool>(isActive),
    };
  }

  Account copyWith({
    int? id,
    String? name,
    String? kind,
    String? bankName,
    String? accountNumber,
    String? ifsc,
    String? upiId,
    double? openingBalance,
    bool? isActive,
  }) => Account(
    id: id ?? this.id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    bankName: bankName ?? this.bankName,
    accountNumber: accountNumber ?? this.accountNumber,
    ifsc: ifsc ?? this.ifsc,
    upiId: upiId ?? this.upiId,
    openingBalance: openingBalance ?? this.openingBalance,
    isActive: isActive ?? this.isActive,
  );
  Account copyWithCompanion(AccountsCompanion data) {
    return Account(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      kind: data.kind.present ? data.kind.value : this.kind,
      bankName: data.bankName.present ? data.bankName.value : this.bankName,
      accountNumber: data.accountNumber.present
          ? data.accountNumber.value
          : this.accountNumber,
      ifsc: data.ifsc.present ? data.ifsc.value : this.ifsc,
      upiId: data.upiId.present ? data.upiId.value : this.upiId,
      openingBalance: data.openingBalance.present
          ? data.openingBalance.value
          : this.openingBalance,
      isActive: data.isActive.present ? data.isActive.value : this.isActive,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Account(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('kind: $kind, ')
          ..write('bankName: $bankName, ')
          ..write('accountNumber: $accountNumber, ')
          ..write('ifsc: $ifsc, ')
          ..write('upiId: $upiId, ')
          ..write('openingBalance: $openingBalance, ')
          ..write('isActive: $isActive')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    kind,
    bankName,
    accountNumber,
    ifsc,
    upiId,
    openingBalance,
    isActive,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Account &&
          other.id == this.id &&
          other.name == this.name &&
          other.kind == this.kind &&
          other.bankName == this.bankName &&
          other.accountNumber == this.accountNumber &&
          other.ifsc == this.ifsc &&
          other.upiId == this.upiId &&
          other.openingBalance == this.openingBalance &&
          other.isActive == this.isActive);
}

class AccountsCompanion extends UpdateCompanion<Account> {
  final Value<int> id;
  final Value<String> name;
  final Value<String> kind;
  final Value<String> bankName;
  final Value<String> accountNumber;
  final Value<String> ifsc;
  final Value<String> upiId;
  final Value<double> openingBalance;
  final Value<bool> isActive;
  const AccountsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.kind = const Value.absent(),
    this.bankName = const Value.absent(),
    this.accountNumber = const Value.absent(),
    this.ifsc = const Value.absent(),
    this.upiId = const Value.absent(),
    this.openingBalance = const Value.absent(),
    this.isActive = const Value.absent(),
  });
  AccountsCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.kind = const Value.absent(),
    this.bankName = const Value.absent(),
    this.accountNumber = const Value.absent(),
    this.ifsc = const Value.absent(),
    this.upiId = const Value.absent(),
    this.openingBalance = const Value.absent(),
    this.isActive = const Value.absent(),
  }) : name = Value(name);
  static Insertable<Account> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<String>? kind,
    Expression<String>? bankName,
    Expression<String>? accountNumber,
    Expression<String>? ifsc,
    Expression<String>? upiId,
    Expression<double>? openingBalance,
    Expression<bool>? isActive,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (kind != null) 'kind': kind,
      if (bankName != null) 'bank_name': bankName,
      if (accountNumber != null) 'account_number': accountNumber,
      if (ifsc != null) 'ifsc': ifsc,
      if (upiId != null) 'upi_id': upiId,
      if (openingBalance != null) 'opening_balance': openingBalance,
      if (isActive != null) 'is_active': isActive,
    });
  }

  AccountsCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<String>? kind,
    Value<String>? bankName,
    Value<String>? accountNumber,
    Value<String>? ifsc,
    Value<String>? upiId,
    Value<double>? openingBalance,
    Value<bool>? isActive,
  }) {
    return AccountsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      bankName: bankName ?? this.bankName,
      accountNumber: accountNumber ?? this.accountNumber,
      ifsc: ifsc ?? this.ifsc,
      upiId: upiId ?? this.upiId,
      openingBalance: openingBalance ?? this.openingBalance,
      isActive: isActive ?? this.isActive,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (bankName.present) {
      map['bank_name'] = Variable<String>(bankName.value);
    }
    if (accountNumber.present) {
      map['account_number'] = Variable<String>(accountNumber.value);
    }
    if (ifsc.present) {
      map['ifsc'] = Variable<String>(ifsc.value);
    }
    if (upiId.present) {
      map['upi_id'] = Variable<String>(upiId.value);
    }
    if (openingBalance.present) {
      map['opening_balance'] = Variable<double>(openingBalance.value);
    }
    if (isActive.present) {
      map['is_active'] = Variable<bool>(isActive.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AccountsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('kind: $kind, ')
          ..write('bankName: $bankName, ')
          ..write('accountNumber: $accountNumber, ')
          ..write('ifsc: $ifsc, ')
          ..write('upiId: $upiId, ')
          ..write('openingBalance: $openingBalance, ')
          ..write('isActive: $isActive')
          ..write(')'))
        .toString();
  }
}

class $TxnsTable extends Txns with TableInfo<$TxnsTable, Txn> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TxnsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  @override
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _prefixMeta = const VerificationMeta('prefix');
  @override
  late final GeneratedColumn<String> prefix = GeneratedColumn<String>(
    'prefix',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _numberMeta = const VerificationMeta('number');
  @override
  late final GeneratedColumn<int> number = GeneratedColumn<int>(
    'number',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _refNoMeta = const VerificationMeta('refNo');
  @override
  late final GeneratedColumn<String> refNo = GeneratedColumn<String>(
    'ref_no',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _dateMeta = const VerificationMeta('date');
  @override
  late final GeneratedColumn<DateTime> date = GeneratedColumn<DateTime>(
    'date',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dueDateMeta = const VerificationMeta(
    'dueDate',
  );
  @override
  late final GeneratedColumn<DateTime> dueDate = GeneratedColumn<DateTime>(
    'due_date',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _partyIdMeta = const VerificationMeta(
    'partyId',
  );
  @override
  late final GeneratedColumn<int> partyId = GeneratedColumn<int>(
    'party_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES parties (id)',
    ),
  );
  static const VerificationMeta _partyNameMeta = const VerificationMeta(
    'partyName',
  );
  @override
  late final GeneratedColumn<String> partyName = GeneratedColumn<String>(
    'party_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _partyGstinMeta = const VerificationMeta(
    'partyGstin',
  );
  @override
  late final GeneratedColumn<String> partyGstin = GeneratedColumn<String>(
    'party_gstin',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _partyPhoneMeta = const VerificationMeta(
    'partyPhone',
  );
  @override
  late final GeneratedColumn<String> partyPhone = GeneratedColumn<String>(
    'party_phone',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _billingAddressMeta = const VerificationMeta(
    'billingAddress',
  );
  @override
  late final GeneratedColumn<String> billingAddress = GeneratedColumn<String>(
    'billing_address',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _shippingAddressMeta = const VerificationMeta(
    'shippingAddress',
  );
  @override
  late final GeneratedColumn<String> shippingAddress = GeneratedColumn<String>(
    'shipping_address',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _placeOfSupplyMeta = const VerificationMeta(
    'placeOfSupply',
  );
  @override
  late final GeneratedColumn<String> placeOfSupply = GeneratedColumn<String>(
    'place_of_supply',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _interStateMeta = const VerificationMeta(
    'interState',
  );
  @override
  late final GeneratedColumn<bool> interState = GeneratedColumn<bool>(
    'inter_state',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("inter_state" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _grossMeta = const VerificationMeta('gross');
  @override
  late final GeneratedColumn<double> gross = GeneratedColumn<double>(
    'gross',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _discountMeta = const VerificationMeta(
    'discount',
  );
  @override
  late final GeneratedColumn<double> discount = GeneratedColumn<double>(
    'discount',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _taxableMeta = const VerificationMeta(
    'taxable',
  );
  @override
  late final GeneratedColumn<double> taxable = GeneratedColumn<double>(
    'taxable',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _cgstMeta = const VerificationMeta('cgst');
  @override
  late final GeneratedColumn<double> cgst = GeneratedColumn<double>(
    'cgst',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _sgstMeta = const VerificationMeta('sgst');
  @override
  late final GeneratedColumn<double> sgst = GeneratedColumn<double>(
    'sgst',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _igstMeta = const VerificationMeta('igst');
  @override
  late final GeneratedColumn<double> igst = GeneratedColumn<double>(
    'igst',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _additionalChargesMeta = const VerificationMeta(
    'additionalCharges',
  );
  @override
  late final GeneratedColumn<double> additionalCharges =
      GeneratedColumn<double>(
        'additional_charges',
        aliasedName,
        false,
        type: DriftSqlType.double,
        requiredDuringInsert: false,
        defaultValue: const Constant(0),
      );
  static const VerificationMeta _roundOffMeta = const VerificationMeta(
    'roundOff',
  );
  @override
  late final GeneratedColumn<double> roundOff = GeneratedColumn<double>(
    'round_off',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _totalMeta = const VerificationMeta('total');
  @override
  late final GeneratedColumn<double> total = GeneratedColumn<double>(
    'total',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _paidMeta = const VerificationMeta('paid');
  @override
  late final GeneratedColumn<double> paid = GeneratedColumn<double>(
    'paid',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<int> accountId = GeneratedColumn<int>(
    'account_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES accounts (id)',
    ),
  );
  static const VerificationMeta _toAccountIdMeta = const VerificationMeta(
    'toAccountId',
  );
  @override
  late final GeneratedColumn<int> toAccountId = GeneratedColumn<int>(
    'to_account_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES accounts (id)',
    ),
  );
  static const VerificationMeta _paymentModeMeta = const VerificationMeta(
    'paymentMode',
  );
  @override
  late final GeneratedColumn<String> paymentMode = GeneratedColumn<String>(
    'payment_mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('Cash'),
  );
  static const VerificationMeta _categoryMeta = const VerificationMeta(
    'category',
  );
  @override
  late final GeneratedColumn<String> category = GeneratedColumn<String>(
    'category',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _notesMeta = const VerificationMeta('notes');
  @override
  late final GeneratedColumn<String> notes = GeneratedColumn<String>(
    'notes',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _termsMeta = const VerificationMeta('terms');
  @override
  late final GeneratedColumn<String> terms = GeneratedColumn<String>(
    'terms',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('active'),
  );
  static const VerificationMeta _linkedTxnIdMeta = const VerificationMeta(
    'linkedTxnId',
  );
  @override
  late final GeneratedColumn<int> linkedTxnId = GeneratedColumn<int>(
    'linked_txn_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    type,
    prefix,
    number,
    refNo,
    date,
    dueDate,
    partyId,
    partyName,
    partyGstin,
    partyPhone,
    billingAddress,
    shippingAddress,
    placeOfSupply,
    interState,
    gross,
    discount,
    taxable,
    cgst,
    sgst,
    igst,
    additionalCharges,
    roundOff,
    total,
    paid,
    accountId,
    toAccountId,
    paymentMode,
    category,
    notes,
    terms,
    status,
    linkedTxnId,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'txns';
  @override
  VerificationContext validateIntegrity(
    Insertable<Txn> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    if (data.containsKey('prefix')) {
      context.handle(
        _prefixMeta,
        prefix.isAcceptableOrUnknown(data['prefix']!, _prefixMeta),
      );
    }
    if (data.containsKey('number')) {
      context.handle(
        _numberMeta,
        number.isAcceptableOrUnknown(data['number']!, _numberMeta),
      );
    }
    if (data.containsKey('ref_no')) {
      context.handle(
        _refNoMeta,
        refNo.isAcceptableOrUnknown(data['ref_no']!, _refNoMeta),
      );
    }
    if (data.containsKey('date')) {
      context.handle(
        _dateMeta,
        date.isAcceptableOrUnknown(data['date']!, _dateMeta),
      );
    } else if (isInserting) {
      context.missing(_dateMeta);
    }
    if (data.containsKey('due_date')) {
      context.handle(
        _dueDateMeta,
        dueDate.isAcceptableOrUnknown(data['due_date']!, _dueDateMeta),
      );
    }
    if (data.containsKey('party_id')) {
      context.handle(
        _partyIdMeta,
        partyId.isAcceptableOrUnknown(data['party_id']!, _partyIdMeta),
      );
    }
    if (data.containsKey('party_name')) {
      context.handle(
        _partyNameMeta,
        partyName.isAcceptableOrUnknown(data['party_name']!, _partyNameMeta),
      );
    }
    if (data.containsKey('party_gstin')) {
      context.handle(
        _partyGstinMeta,
        partyGstin.isAcceptableOrUnknown(data['party_gstin']!, _partyGstinMeta),
      );
    }
    if (data.containsKey('party_phone')) {
      context.handle(
        _partyPhoneMeta,
        partyPhone.isAcceptableOrUnknown(data['party_phone']!, _partyPhoneMeta),
      );
    }
    if (data.containsKey('billing_address')) {
      context.handle(
        _billingAddressMeta,
        billingAddress.isAcceptableOrUnknown(
          data['billing_address']!,
          _billingAddressMeta,
        ),
      );
    }
    if (data.containsKey('shipping_address')) {
      context.handle(
        _shippingAddressMeta,
        shippingAddress.isAcceptableOrUnknown(
          data['shipping_address']!,
          _shippingAddressMeta,
        ),
      );
    }
    if (data.containsKey('place_of_supply')) {
      context.handle(
        _placeOfSupplyMeta,
        placeOfSupply.isAcceptableOrUnknown(
          data['place_of_supply']!,
          _placeOfSupplyMeta,
        ),
      );
    }
    if (data.containsKey('inter_state')) {
      context.handle(
        _interStateMeta,
        interState.isAcceptableOrUnknown(data['inter_state']!, _interStateMeta),
      );
    }
    if (data.containsKey('gross')) {
      context.handle(
        _grossMeta,
        gross.isAcceptableOrUnknown(data['gross']!, _grossMeta),
      );
    }
    if (data.containsKey('discount')) {
      context.handle(
        _discountMeta,
        discount.isAcceptableOrUnknown(data['discount']!, _discountMeta),
      );
    }
    if (data.containsKey('taxable')) {
      context.handle(
        _taxableMeta,
        taxable.isAcceptableOrUnknown(data['taxable']!, _taxableMeta),
      );
    }
    if (data.containsKey('cgst')) {
      context.handle(
        _cgstMeta,
        cgst.isAcceptableOrUnknown(data['cgst']!, _cgstMeta),
      );
    }
    if (data.containsKey('sgst')) {
      context.handle(
        _sgstMeta,
        sgst.isAcceptableOrUnknown(data['sgst']!, _sgstMeta),
      );
    }
    if (data.containsKey('igst')) {
      context.handle(
        _igstMeta,
        igst.isAcceptableOrUnknown(data['igst']!, _igstMeta),
      );
    }
    if (data.containsKey('additional_charges')) {
      context.handle(
        _additionalChargesMeta,
        additionalCharges.isAcceptableOrUnknown(
          data['additional_charges']!,
          _additionalChargesMeta,
        ),
      );
    }
    if (data.containsKey('round_off')) {
      context.handle(
        _roundOffMeta,
        roundOff.isAcceptableOrUnknown(data['round_off']!, _roundOffMeta),
      );
    }
    if (data.containsKey('total')) {
      context.handle(
        _totalMeta,
        total.isAcceptableOrUnknown(data['total']!, _totalMeta),
      );
    }
    if (data.containsKey('paid')) {
      context.handle(
        _paidMeta,
        paid.isAcceptableOrUnknown(data['paid']!, _paidMeta),
      );
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    }
    if (data.containsKey('to_account_id')) {
      context.handle(
        _toAccountIdMeta,
        toAccountId.isAcceptableOrUnknown(
          data['to_account_id']!,
          _toAccountIdMeta,
        ),
      );
    }
    if (data.containsKey('payment_mode')) {
      context.handle(
        _paymentModeMeta,
        paymentMode.isAcceptableOrUnknown(
          data['payment_mode']!,
          _paymentModeMeta,
        ),
      );
    }
    if (data.containsKey('category')) {
      context.handle(
        _categoryMeta,
        category.isAcceptableOrUnknown(data['category']!, _categoryMeta),
      );
    }
    if (data.containsKey('notes')) {
      context.handle(
        _notesMeta,
        notes.isAcceptableOrUnknown(data['notes']!, _notesMeta),
      );
    }
    if (data.containsKey('terms')) {
      context.handle(
        _termsMeta,
        terms.isAcceptableOrUnknown(data['terms']!, _termsMeta),
      );
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    if (data.containsKey('linked_txn_id')) {
      context.handle(
        _linkedTxnIdMeta,
        linkedTxnId.isAcceptableOrUnknown(
          data['linked_txn_id']!,
          _linkedTxnIdMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Txn map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Txn(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
      prefix: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}prefix'],
      )!,
      number: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}number'],
      )!,
      refNo: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ref_no'],
      )!,
      date: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}date'],
      )!,
      dueDate: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}due_date'],
      ),
      partyId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}party_id'],
      ),
      partyName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}party_name'],
      )!,
      partyGstin: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}party_gstin'],
      )!,
      partyPhone: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}party_phone'],
      )!,
      billingAddress: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}billing_address'],
      )!,
      shippingAddress: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}shipping_address'],
      )!,
      placeOfSupply: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}place_of_supply'],
      )!,
      interState: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}inter_state'],
      )!,
      gross: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}gross'],
      )!,
      discount: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}discount'],
      )!,
      taxable: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}taxable'],
      )!,
      cgst: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}cgst'],
      )!,
      sgst: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}sgst'],
      )!,
      igst: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}igst'],
      )!,
      additionalCharges: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}additional_charges'],
      )!,
      roundOff: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}round_off'],
      )!,
      total: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}total'],
      )!,
      paid: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}paid'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}account_id'],
      ),
      toAccountId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}to_account_id'],
      ),
      paymentMode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payment_mode'],
      )!,
      category: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}category'],
      )!,
      notes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notes'],
      )!,
      terms: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}terms'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      linkedTxnId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}linked_txn_id'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $TxnsTable createAlias(String alias) {
    return $TxnsTable(attachedDatabase, alias);
  }
}

class Txn extends DataClass implements Insertable<Txn> {
  final int id;

  /// [TxnType.name]
  final String type;
  final String prefix;
  final int number;

  /// Free reference: supplier bill no, original invoice no, cheque no.
  final String refNo;
  final DateTime date;
  final DateTime? dueDate;
  final int? partyId;
  final String partyName;
  final String partyGstin;
  final String partyPhone;
  final String billingAddress;
  final String shippingAddress;
  final String placeOfSupply;
  final bool interState;
  final double gross;
  final double discount;
  final double taxable;
  final double cgst;
  final double sgst;
  final double igst;
  final double additionalCharges;
  final double roundOff;
  final double total;

  /// Amount received or paid at the time of the document.
  final double paid;
  final int? accountId;
  final int? toAccountId;
  final String paymentMode;
  final String category;
  final String notes;
  final String terms;

  /// active, converted or cancelled; with `deleted:` in front while the
  /// document is in the recycle bin (see `isDeleted` in books.dart).
  final String status;
  final int? linkedTxnId;
  final DateTime createdAt;
  final DateTime updatedAt;
  const Txn({
    required this.id,
    required this.type,
    required this.prefix,
    required this.number,
    required this.refNo,
    required this.date,
    this.dueDate,
    this.partyId,
    required this.partyName,
    required this.partyGstin,
    required this.partyPhone,
    required this.billingAddress,
    required this.shippingAddress,
    required this.placeOfSupply,
    required this.interState,
    required this.gross,
    required this.discount,
    required this.taxable,
    required this.cgst,
    required this.sgst,
    required this.igst,
    required this.additionalCharges,
    required this.roundOff,
    required this.total,
    required this.paid,
    this.accountId,
    this.toAccountId,
    required this.paymentMode,
    required this.category,
    required this.notes,
    required this.terms,
    required this.status,
    this.linkedTxnId,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['type'] = Variable<String>(type);
    map['prefix'] = Variable<String>(prefix);
    map['number'] = Variable<int>(number);
    map['ref_no'] = Variable<String>(refNo);
    map['date'] = Variable<DateTime>(date);
    if (!nullToAbsent || dueDate != null) {
      map['due_date'] = Variable<DateTime>(dueDate);
    }
    if (!nullToAbsent || partyId != null) {
      map['party_id'] = Variable<int>(partyId);
    }
    map['party_name'] = Variable<String>(partyName);
    map['party_gstin'] = Variable<String>(partyGstin);
    map['party_phone'] = Variable<String>(partyPhone);
    map['billing_address'] = Variable<String>(billingAddress);
    map['shipping_address'] = Variable<String>(shippingAddress);
    map['place_of_supply'] = Variable<String>(placeOfSupply);
    map['inter_state'] = Variable<bool>(interState);
    map['gross'] = Variable<double>(gross);
    map['discount'] = Variable<double>(discount);
    map['taxable'] = Variable<double>(taxable);
    map['cgst'] = Variable<double>(cgst);
    map['sgst'] = Variable<double>(sgst);
    map['igst'] = Variable<double>(igst);
    map['additional_charges'] = Variable<double>(additionalCharges);
    map['round_off'] = Variable<double>(roundOff);
    map['total'] = Variable<double>(total);
    map['paid'] = Variable<double>(paid);
    if (!nullToAbsent || accountId != null) {
      map['account_id'] = Variable<int>(accountId);
    }
    if (!nullToAbsent || toAccountId != null) {
      map['to_account_id'] = Variable<int>(toAccountId);
    }
    map['payment_mode'] = Variable<String>(paymentMode);
    map['category'] = Variable<String>(category);
    map['notes'] = Variable<String>(notes);
    map['terms'] = Variable<String>(terms);
    map['status'] = Variable<String>(status);
    if (!nullToAbsent || linkedTxnId != null) {
      map['linked_txn_id'] = Variable<int>(linkedTxnId);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  TxnsCompanion toCompanion(bool nullToAbsent) {
    return TxnsCompanion(
      id: Value(id),
      type: Value(type),
      prefix: Value(prefix),
      number: Value(number),
      refNo: Value(refNo),
      date: Value(date),
      dueDate: dueDate == null && nullToAbsent
          ? const Value.absent()
          : Value(dueDate),
      partyId: partyId == null && nullToAbsent
          ? const Value.absent()
          : Value(partyId),
      partyName: Value(partyName),
      partyGstin: Value(partyGstin),
      partyPhone: Value(partyPhone),
      billingAddress: Value(billingAddress),
      shippingAddress: Value(shippingAddress),
      placeOfSupply: Value(placeOfSupply),
      interState: Value(interState),
      gross: Value(gross),
      discount: Value(discount),
      taxable: Value(taxable),
      cgst: Value(cgst),
      sgst: Value(sgst),
      igst: Value(igst),
      additionalCharges: Value(additionalCharges),
      roundOff: Value(roundOff),
      total: Value(total),
      paid: Value(paid),
      accountId: accountId == null && nullToAbsent
          ? const Value.absent()
          : Value(accountId),
      toAccountId: toAccountId == null && nullToAbsent
          ? const Value.absent()
          : Value(toAccountId),
      paymentMode: Value(paymentMode),
      category: Value(category),
      notes: Value(notes),
      terms: Value(terms),
      status: Value(status),
      linkedTxnId: linkedTxnId == null && nullToAbsent
          ? const Value.absent()
          : Value(linkedTxnId),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory Txn.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Txn(
      id: serializer.fromJson<int>(json['id']),
      type: serializer.fromJson<String>(json['type']),
      prefix: serializer.fromJson<String>(json['prefix']),
      number: serializer.fromJson<int>(json['number']),
      refNo: serializer.fromJson<String>(json['refNo']),
      date: serializer.fromJson<DateTime>(json['date']),
      dueDate: serializer.fromJson<DateTime?>(json['dueDate']),
      partyId: serializer.fromJson<int?>(json['partyId']),
      partyName: serializer.fromJson<String>(json['partyName']),
      partyGstin: serializer.fromJson<String>(json['partyGstin']),
      partyPhone: serializer.fromJson<String>(json['partyPhone']),
      billingAddress: serializer.fromJson<String>(json['billingAddress']),
      shippingAddress: serializer.fromJson<String>(json['shippingAddress']),
      placeOfSupply: serializer.fromJson<String>(json['placeOfSupply']),
      interState: serializer.fromJson<bool>(json['interState']),
      gross: serializer.fromJson<double>(json['gross']),
      discount: serializer.fromJson<double>(json['discount']),
      taxable: serializer.fromJson<double>(json['taxable']),
      cgst: serializer.fromJson<double>(json['cgst']),
      sgst: serializer.fromJson<double>(json['sgst']),
      igst: serializer.fromJson<double>(json['igst']),
      additionalCharges: serializer.fromJson<double>(json['additionalCharges']),
      roundOff: serializer.fromJson<double>(json['roundOff']),
      total: serializer.fromJson<double>(json['total']),
      paid: serializer.fromJson<double>(json['paid']),
      accountId: serializer.fromJson<int?>(json['accountId']),
      toAccountId: serializer.fromJson<int?>(json['toAccountId']),
      paymentMode: serializer.fromJson<String>(json['paymentMode']),
      category: serializer.fromJson<String>(json['category']),
      notes: serializer.fromJson<String>(json['notes']),
      terms: serializer.fromJson<String>(json['terms']),
      status: serializer.fromJson<String>(json['status']),
      linkedTxnId: serializer.fromJson<int?>(json['linkedTxnId']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'type': serializer.toJson<String>(type),
      'prefix': serializer.toJson<String>(prefix),
      'number': serializer.toJson<int>(number),
      'refNo': serializer.toJson<String>(refNo),
      'date': serializer.toJson<DateTime>(date),
      'dueDate': serializer.toJson<DateTime?>(dueDate),
      'partyId': serializer.toJson<int?>(partyId),
      'partyName': serializer.toJson<String>(partyName),
      'partyGstin': serializer.toJson<String>(partyGstin),
      'partyPhone': serializer.toJson<String>(partyPhone),
      'billingAddress': serializer.toJson<String>(billingAddress),
      'shippingAddress': serializer.toJson<String>(shippingAddress),
      'placeOfSupply': serializer.toJson<String>(placeOfSupply),
      'interState': serializer.toJson<bool>(interState),
      'gross': serializer.toJson<double>(gross),
      'discount': serializer.toJson<double>(discount),
      'taxable': serializer.toJson<double>(taxable),
      'cgst': serializer.toJson<double>(cgst),
      'sgst': serializer.toJson<double>(sgst),
      'igst': serializer.toJson<double>(igst),
      'additionalCharges': serializer.toJson<double>(additionalCharges),
      'roundOff': serializer.toJson<double>(roundOff),
      'total': serializer.toJson<double>(total),
      'paid': serializer.toJson<double>(paid),
      'accountId': serializer.toJson<int?>(accountId),
      'toAccountId': serializer.toJson<int?>(toAccountId),
      'paymentMode': serializer.toJson<String>(paymentMode),
      'category': serializer.toJson<String>(category),
      'notes': serializer.toJson<String>(notes),
      'terms': serializer.toJson<String>(terms),
      'status': serializer.toJson<String>(status),
      'linkedTxnId': serializer.toJson<int?>(linkedTxnId),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  Txn copyWith({
    int? id,
    String? type,
    String? prefix,
    int? number,
    String? refNo,
    DateTime? date,
    Value<DateTime?> dueDate = const Value.absent(),
    Value<int?> partyId = const Value.absent(),
    String? partyName,
    String? partyGstin,
    String? partyPhone,
    String? billingAddress,
    String? shippingAddress,
    String? placeOfSupply,
    bool? interState,
    double? gross,
    double? discount,
    double? taxable,
    double? cgst,
    double? sgst,
    double? igst,
    double? additionalCharges,
    double? roundOff,
    double? total,
    double? paid,
    Value<int?> accountId = const Value.absent(),
    Value<int?> toAccountId = const Value.absent(),
    String? paymentMode,
    String? category,
    String? notes,
    String? terms,
    String? status,
    Value<int?> linkedTxnId = const Value.absent(),
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => Txn(
    id: id ?? this.id,
    type: type ?? this.type,
    prefix: prefix ?? this.prefix,
    number: number ?? this.number,
    refNo: refNo ?? this.refNo,
    date: date ?? this.date,
    dueDate: dueDate.present ? dueDate.value : this.dueDate,
    partyId: partyId.present ? partyId.value : this.partyId,
    partyName: partyName ?? this.partyName,
    partyGstin: partyGstin ?? this.partyGstin,
    partyPhone: partyPhone ?? this.partyPhone,
    billingAddress: billingAddress ?? this.billingAddress,
    shippingAddress: shippingAddress ?? this.shippingAddress,
    placeOfSupply: placeOfSupply ?? this.placeOfSupply,
    interState: interState ?? this.interState,
    gross: gross ?? this.gross,
    discount: discount ?? this.discount,
    taxable: taxable ?? this.taxable,
    cgst: cgst ?? this.cgst,
    sgst: sgst ?? this.sgst,
    igst: igst ?? this.igst,
    additionalCharges: additionalCharges ?? this.additionalCharges,
    roundOff: roundOff ?? this.roundOff,
    total: total ?? this.total,
    paid: paid ?? this.paid,
    accountId: accountId.present ? accountId.value : this.accountId,
    toAccountId: toAccountId.present ? toAccountId.value : this.toAccountId,
    paymentMode: paymentMode ?? this.paymentMode,
    category: category ?? this.category,
    notes: notes ?? this.notes,
    terms: terms ?? this.terms,
    status: status ?? this.status,
    linkedTxnId: linkedTxnId.present ? linkedTxnId.value : this.linkedTxnId,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  Txn copyWithCompanion(TxnsCompanion data) {
    return Txn(
      id: data.id.present ? data.id.value : this.id,
      type: data.type.present ? data.type.value : this.type,
      prefix: data.prefix.present ? data.prefix.value : this.prefix,
      number: data.number.present ? data.number.value : this.number,
      refNo: data.refNo.present ? data.refNo.value : this.refNo,
      date: data.date.present ? data.date.value : this.date,
      dueDate: data.dueDate.present ? data.dueDate.value : this.dueDate,
      partyId: data.partyId.present ? data.partyId.value : this.partyId,
      partyName: data.partyName.present ? data.partyName.value : this.partyName,
      partyGstin: data.partyGstin.present
          ? data.partyGstin.value
          : this.partyGstin,
      partyPhone: data.partyPhone.present
          ? data.partyPhone.value
          : this.partyPhone,
      billingAddress: data.billingAddress.present
          ? data.billingAddress.value
          : this.billingAddress,
      shippingAddress: data.shippingAddress.present
          ? data.shippingAddress.value
          : this.shippingAddress,
      placeOfSupply: data.placeOfSupply.present
          ? data.placeOfSupply.value
          : this.placeOfSupply,
      interState: data.interState.present
          ? data.interState.value
          : this.interState,
      gross: data.gross.present ? data.gross.value : this.gross,
      discount: data.discount.present ? data.discount.value : this.discount,
      taxable: data.taxable.present ? data.taxable.value : this.taxable,
      cgst: data.cgst.present ? data.cgst.value : this.cgst,
      sgst: data.sgst.present ? data.sgst.value : this.sgst,
      igst: data.igst.present ? data.igst.value : this.igst,
      additionalCharges: data.additionalCharges.present
          ? data.additionalCharges.value
          : this.additionalCharges,
      roundOff: data.roundOff.present ? data.roundOff.value : this.roundOff,
      total: data.total.present ? data.total.value : this.total,
      paid: data.paid.present ? data.paid.value : this.paid,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      toAccountId: data.toAccountId.present
          ? data.toAccountId.value
          : this.toAccountId,
      paymentMode: data.paymentMode.present
          ? data.paymentMode.value
          : this.paymentMode,
      category: data.category.present ? data.category.value : this.category,
      notes: data.notes.present ? data.notes.value : this.notes,
      terms: data.terms.present ? data.terms.value : this.terms,
      status: data.status.present ? data.status.value : this.status,
      linkedTxnId: data.linkedTxnId.present
          ? data.linkedTxnId.value
          : this.linkedTxnId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Txn(')
          ..write('id: $id, ')
          ..write('type: $type, ')
          ..write('prefix: $prefix, ')
          ..write('number: $number, ')
          ..write('refNo: $refNo, ')
          ..write('date: $date, ')
          ..write('dueDate: $dueDate, ')
          ..write('partyId: $partyId, ')
          ..write('partyName: $partyName, ')
          ..write('partyGstin: $partyGstin, ')
          ..write('partyPhone: $partyPhone, ')
          ..write('billingAddress: $billingAddress, ')
          ..write('shippingAddress: $shippingAddress, ')
          ..write('placeOfSupply: $placeOfSupply, ')
          ..write('interState: $interState, ')
          ..write('gross: $gross, ')
          ..write('discount: $discount, ')
          ..write('taxable: $taxable, ')
          ..write('cgst: $cgst, ')
          ..write('sgst: $sgst, ')
          ..write('igst: $igst, ')
          ..write('additionalCharges: $additionalCharges, ')
          ..write('roundOff: $roundOff, ')
          ..write('total: $total, ')
          ..write('paid: $paid, ')
          ..write('accountId: $accountId, ')
          ..write('toAccountId: $toAccountId, ')
          ..write('paymentMode: $paymentMode, ')
          ..write('category: $category, ')
          ..write('notes: $notes, ')
          ..write('terms: $terms, ')
          ..write('status: $status, ')
          ..write('linkedTxnId: $linkedTxnId, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    type,
    prefix,
    number,
    refNo,
    date,
    dueDate,
    partyId,
    partyName,
    partyGstin,
    partyPhone,
    billingAddress,
    shippingAddress,
    placeOfSupply,
    interState,
    gross,
    discount,
    taxable,
    cgst,
    sgst,
    igst,
    additionalCharges,
    roundOff,
    total,
    paid,
    accountId,
    toAccountId,
    paymentMode,
    category,
    notes,
    terms,
    status,
    linkedTxnId,
    createdAt,
    updatedAt,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Txn &&
          other.id == this.id &&
          other.type == this.type &&
          other.prefix == this.prefix &&
          other.number == this.number &&
          other.refNo == this.refNo &&
          other.date == this.date &&
          other.dueDate == this.dueDate &&
          other.partyId == this.partyId &&
          other.partyName == this.partyName &&
          other.partyGstin == this.partyGstin &&
          other.partyPhone == this.partyPhone &&
          other.billingAddress == this.billingAddress &&
          other.shippingAddress == this.shippingAddress &&
          other.placeOfSupply == this.placeOfSupply &&
          other.interState == this.interState &&
          other.gross == this.gross &&
          other.discount == this.discount &&
          other.taxable == this.taxable &&
          other.cgst == this.cgst &&
          other.sgst == this.sgst &&
          other.igst == this.igst &&
          other.additionalCharges == this.additionalCharges &&
          other.roundOff == this.roundOff &&
          other.total == this.total &&
          other.paid == this.paid &&
          other.accountId == this.accountId &&
          other.toAccountId == this.toAccountId &&
          other.paymentMode == this.paymentMode &&
          other.category == this.category &&
          other.notes == this.notes &&
          other.terms == this.terms &&
          other.status == this.status &&
          other.linkedTxnId == this.linkedTxnId &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class TxnsCompanion extends UpdateCompanion<Txn> {
  final Value<int> id;
  final Value<String> type;
  final Value<String> prefix;
  final Value<int> number;
  final Value<String> refNo;
  final Value<DateTime> date;
  final Value<DateTime?> dueDate;
  final Value<int?> partyId;
  final Value<String> partyName;
  final Value<String> partyGstin;
  final Value<String> partyPhone;
  final Value<String> billingAddress;
  final Value<String> shippingAddress;
  final Value<String> placeOfSupply;
  final Value<bool> interState;
  final Value<double> gross;
  final Value<double> discount;
  final Value<double> taxable;
  final Value<double> cgst;
  final Value<double> sgst;
  final Value<double> igst;
  final Value<double> additionalCharges;
  final Value<double> roundOff;
  final Value<double> total;
  final Value<double> paid;
  final Value<int?> accountId;
  final Value<int?> toAccountId;
  final Value<String> paymentMode;
  final Value<String> category;
  final Value<String> notes;
  final Value<String> terms;
  final Value<String> status;
  final Value<int?> linkedTxnId;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  const TxnsCompanion({
    this.id = const Value.absent(),
    this.type = const Value.absent(),
    this.prefix = const Value.absent(),
    this.number = const Value.absent(),
    this.refNo = const Value.absent(),
    this.date = const Value.absent(),
    this.dueDate = const Value.absent(),
    this.partyId = const Value.absent(),
    this.partyName = const Value.absent(),
    this.partyGstin = const Value.absent(),
    this.partyPhone = const Value.absent(),
    this.billingAddress = const Value.absent(),
    this.shippingAddress = const Value.absent(),
    this.placeOfSupply = const Value.absent(),
    this.interState = const Value.absent(),
    this.gross = const Value.absent(),
    this.discount = const Value.absent(),
    this.taxable = const Value.absent(),
    this.cgst = const Value.absent(),
    this.sgst = const Value.absent(),
    this.igst = const Value.absent(),
    this.additionalCharges = const Value.absent(),
    this.roundOff = const Value.absent(),
    this.total = const Value.absent(),
    this.paid = const Value.absent(),
    this.accountId = const Value.absent(),
    this.toAccountId = const Value.absent(),
    this.paymentMode = const Value.absent(),
    this.category = const Value.absent(),
    this.notes = const Value.absent(),
    this.terms = const Value.absent(),
    this.status = const Value.absent(),
    this.linkedTxnId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  TxnsCompanion.insert({
    this.id = const Value.absent(),
    required String type,
    this.prefix = const Value.absent(),
    this.number = const Value.absent(),
    this.refNo = const Value.absent(),
    required DateTime date,
    this.dueDate = const Value.absent(),
    this.partyId = const Value.absent(),
    this.partyName = const Value.absent(),
    this.partyGstin = const Value.absent(),
    this.partyPhone = const Value.absent(),
    this.billingAddress = const Value.absent(),
    this.shippingAddress = const Value.absent(),
    this.placeOfSupply = const Value.absent(),
    this.interState = const Value.absent(),
    this.gross = const Value.absent(),
    this.discount = const Value.absent(),
    this.taxable = const Value.absent(),
    this.cgst = const Value.absent(),
    this.sgst = const Value.absent(),
    this.igst = const Value.absent(),
    this.additionalCharges = const Value.absent(),
    this.roundOff = const Value.absent(),
    this.total = const Value.absent(),
    this.paid = const Value.absent(),
    this.accountId = const Value.absent(),
    this.toAccountId = const Value.absent(),
    this.paymentMode = const Value.absent(),
    this.category = const Value.absent(),
    this.notes = const Value.absent(),
    this.terms = const Value.absent(),
    this.status = const Value.absent(),
    this.linkedTxnId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
  }) : type = Value(type),
       date = Value(date);
  static Insertable<Txn> custom({
    Expression<int>? id,
    Expression<String>? type,
    Expression<String>? prefix,
    Expression<int>? number,
    Expression<String>? refNo,
    Expression<DateTime>? date,
    Expression<DateTime>? dueDate,
    Expression<int>? partyId,
    Expression<String>? partyName,
    Expression<String>? partyGstin,
    Expression<String>? partyPhone,
    Expression<String>? billingAddress,
    Expression<String>? shippingAddress,
    Expression<String>? placeOfSupply,
    Expression<bool>? interState,
    Expression<double>? gross,
    Expression<double>? discount,
    Expression<double>? taxable,
    Expression<double>? cgst,
    Expression<double>? sgst,
    Expression<double>? igst,
    Expression<double>? additionalCharges,
    Expression<double>? roundOff,
    Expression<double>? total,
    Expression<double>? paid,
    Expression<int>? accountId,
    Expression<int>? toAccountId,
    Expression<String>? paymentMode,
    Expression<String>? category,
    Expression<String>? notes,
    Expression<String>? terms,
    Expression<String>? status,
    Expression<int>? linkedTxnId,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (type != null) 'type': type,
      if (prefix != null) 'prefix': prefix,
      if (number != null) 'number': number,
      if (refNo != null) 'ref_no': refNo,
      if (date != null) 'date': date,
      if (dueDate != null) 'due_date': dueDate,
      if (partyId != null) 'party_id': partyId,
      if (partyName != null) 'party_name': partyName,
      if (partyGstin != null) 'party_gstin': partyGstin,
      if (partyPhone != null) 'party_phone': partyPhone,
      if (billingAddress != null) 'billing_address': billingAddress,
      if (shippingAddress != null) 'shipping_address': shippingAddress,
      if (placeOfSupply != null) 'place_of_supply': placeOfSupply,
      if (interState != null) 'inter_state': interState,
      if (gross != null) 'gross': gross,
      if (discount != null) 'discount': discount,
      if (taxable != null) 'taxable': taxable,
      if (cgst != null) 'cgst': cgst,
      if (sgst != null) 'sgst': sgst,
      if (igst != null) 'igst': igst,
      if (additionalCharges != null) 'additional_charges': additionalCharges,
      if (roundOff != null) 'round_off': roundOff,
      if (total != null) 'total': total,
      if (paid != null) 'paid': paid,
      if (accountId != null) 'account_id': accountId,
      if (toAccountId != null) 'to_account_id': toAccountId,
      if (paymentMode != null) 'payment_mode': paymentMode,
      if (category != null) 'category': category,
      if (notes != null) 'notes': notes,
      if (terms != null) 'terms': terms,
      if (status != null) 'status': status,
      if (linkedTxnId != null) 'linked_txn_id': linkedTxnId,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  TxnsCompanion copyWith({
    Value<int>? id,
    Value<String>? type,
    Value<String>? prefix,
    Value<int>? number,
    Value<String>? refNo,
    Value<DateTime>? date,
    Value<DateTime?>? dueDate,
    Value<int?>? partyId,
    Value<String>? partyName,
    Value<String>? partyGstin,
    Value<String>? partyPhone,
    Value<String>? billingAddress,
    Value<String>? shippingAddress,
    Value<String>? placeOfSupply,
    Value<bool>? interState,
    Value<double>? gross,
    Value<double>? discount,
    Value<double>? taxable,
    Value<double>? cgst,
    Value<double>? sgst,
    Value<double>? igst,
    Value<double>? additionalCharges,
    Value<double>? roundOff,
    Value<double>? total,
    Value<double>? paid,
    Value<int?>? accountId,
    Value<int?>? toAccountId,
    Value<String>? paymentMode,
    Value<String>? category,
    Value<String>? notes,
    Value<String>? terms,
    Value<String>? status,
    Value<int?>? linkedTxnId,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
  }) {
    return TxnsCompanion(
      id: id ?? this.id,
      type: type ?? this.type,
      prefix: prefix ?? this.prefix,
      number: number ?? this.number,
      refNo: refNo ?? this.refNo,
      date: date ?? this.date,
      dueDate: dueDate ?? this.dueDate,
      partyId: partyId ?? this.partyId,
      partyName: partyName ?? this.partyName,
      partyGstin: partyGstin ?? this.partyGstin,
      partyPhone: partyPhone ?? this.partyPhone,
      billingAddress: billingAddress ?? this.billingAddress,
      shippingAddress: shippingAddress ?? this.shippingAddress,
      placeOfSupply: placeOfSupply ?? this.placeOfSupply,
      interState: interState ?? this.interState,
      gross: gross ?? this.gross,
      discount: discount ?? this.discount,
      taxable: taxable ?? this.taxable,
      cgst: cgst ?? this.cgst,
      sgst: sgst ?? this.sgst,
      igst: igst ?? this.igst,
      additionalCharges: additionalCharges ?? this.additionalCharges,
      roundOff: roundOff ?? this.roundOff,
      total: total ?? this.total,
      paid: paid ?? this.paid,
      accountId: accountId ?? this.accountId,
      toAccountId: toAccountId ?? this.toAccountId,
      paymentMode: paymentMode ?? this.paymentMode,
      category: category ?? this.category,
      notes: notes ?? this.notes,
      terms: terms ?? this.terms,
      status: status ?? this.status,
      linkedTxnId: linkedTxnId ?? this.linkedTxnId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (prefix.present) {
      map['prefix'] = Variable<String>(prefix.value);
    }
    if (number.present) {
      map['number'] = Variable<int>(number.value);
    }
    if (refNo.present) {
      map['ref_no'] = Variable<String>(refNo.value);
    }
    if (date.present) {
      map['date'] = Variable<DateTime>(date.value);
    }
    if (dueDate.present) {
      map['due_date'] = Variable<DateTime>(dueDate.value);
    }
    if (partyId.present) {
      map['party_id'] = Variable<int>(partyId.value);
    }
    if (partyName.present) {
      map['party_name'] = Variable<String>(partyName.value);
    }
    if (partyGstin.present) {
      map['party_gstin'] = Variable<String>(partyGstin.value);
    }
    if (partyPhone.present) {
      map['party_phone'] = Variable<String>(partyPhone.value);
    }
    if (billingAddress.present) {
      map['billing_address'] = Variable<String>(billingAddress.value);
    }
    if (shippingAddress.present) {
      map['shipping_address'] = Variable<String>(shippingAddress.value);
    }
    if (placeOfSupply.present) {
      map['place_of_supply'] = Variable<String>(placeOfSupply.value);
    }
    if (interState.present) {
      map['inter_state'] = Variable<bool>(interState.value);
    }
    if (gross.present) {
      map['gross'] = Variable<double>(gross.value);
    }
    if (discount.present) {
      map['discount'] = Variable<double>(discount.value);
    }
    if (taxable.present) {
      map['taxable'] = Variable<double>(taxable.value);
    }
    if (cgst.present) {
      map['cgst'] = Variable<double>(cgst.value);
    }
    if (sgst.present) {
      map['sgst'] = Variable<double>(sgst.value);
    }
    if (igst.present) {
      map['igst'] = Variable<double>(igst.value);
    }
    if (additionalCharges.present) {
      map['additional_charges'] = Variable<double>(additionalCharges.value);
    }
    if (roundOff.present) {
      map['round_off'] = Variable<double>(roundOff.value);
    }
    if (total.present) {
      map['total'] = Variable<double>(total.value);
    }
    if (paid.present) {
      map['paid'] = Variable<double>(paid.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<int>(accountId.value);
    }
    if (toAccountId.present) {
      map['to_account_id'] = Variable<int>(toAccountId.value);
    }
    if (paymentMode.present) {
      map['payment_mode'] = Variable<String>(paymentMode.value);
    }
    if (category.present) {
      map['category'] = Variable<String>(category.value);
    }
    if (notes.present) {
      map['notes'] = Variable<String>(notes.value);
    }
    if (terms.present) {
      map['terms'] = Variable<String>(terms.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (linkedTxnId.present) {
      map['linked_txn_id'] = Variable<int>(linkedTxnId.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TxnsCompanion(')
          ..write('id: $id, ')
          ..write('type: $type, ')
          ..write('prefix: $prefix, ')
          ..write('number: $number, ')
          ..write('refNo: $refNo, ')
          ..write('date: $date, ')
          ..write('dueDate: $dueDate, ')
          ..write('partyId: $partyId, ')
          ..write('partyName: $partyName, ')
          ..write('partyGstin: $partyGstin, ')
          ..write('partyPhone: $partyPhone, ')
          ..write('billingAddress: $billingAddress, ')
          ..write('shippingAddress: $shippingAddress, ')
          ..write('placeOfSupply: $placeOfSupply, ')
          ..write('interState: $interState, ')
          ..write('gross: $gross, ')
          ..write('discount: $discount, ')
          ..write('taxable: $taxable, ')
          ..write('cgst: $cgst, ')
          ..write('sgst: $sgst, ')
          ..write('igst: $igst, ')
          ..write('additionalCharges: $additionalCharges, ')
          ..write('roundOff: $roundOff, ')
          ..write('total: $total, ')
          ..write('paid: $paid, ')
          ..write('accountId: $accountId, ')
          ..write('toAccountId: $toAccountId, ')
          ..write('paymentMode: $paymentMode, ')
          ..write('category: $category, ')
          ..write('notes: $notes, ')
          ..write('terms: $terms, ')
          ..write('status: $status, ')
          ..write('linkedTxnId: $linkedTxnId, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $TxnLinesTable extends TxnLines with TableInfo<$TxnLinesTable, TxnLine> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TxnLinesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _txnIdMeta = const VerificationMeta('txnId');
  @override
  late final GeneratedColumn<int> txnId = GeneratedColumn<int>(
    'txn_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES txns (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _itemIdMeta = const VerificationMeta('itemId');
  @override
  late final GeneratedColumn<int> itemId = GeneratedColumn<int>(
    'item_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id)',
    ),
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _descriptionMeta = const VerificationMeta(
    'description',
  );
  @override
  late final GeneratedColumn<String> description = GeneratedColumn<String>(
    'description',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _hsnMeta = const VerificationMeta('hsn');
  @override
  late final GeneratedColumn<String> hsn = GeneratedColumn<String>(
    'hsn',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _unitMeta = const VerificationMeta('unit');
  @override
  late final GeneratedColumn<String> unit = GeneratedColumn<String>(
    'unit',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _qtyMeta = const VerificationMeta('qty');
  @override
  late final GeneratedColumn<double> qty = GeneratedColumn<double>(
    'qty',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _unitFactorMeta = const VerificationMeta(
    'unitFactor',
  );
  @override
  late final GeneratedColumn<double> unitFactor = GeneratedColumn<double>(
    'unit_factor',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _rateMeta = const VerificationMeta('rate');
  @override
  late final GeneratedColumn<double> rate = GeneratedColumn<double>(
    'rate',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _discountPercentMeta = const VerificationMeta(
    'discountPercent',
  );
  @override
  late final GeneratedColumn<double> discountPercent = GeneratedColumn<double>(
    'discount_percent',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _discountMeta = const VerificationMeta(
    'discount',
  );
  @override
  late final GeneratedColumn<double> discount = GeneratedColumn<double>(
    'discount',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _taxRateMeta = const VerificationMeta(
    'taxRate',
  );
  @override
  late final GeneratedColumn<double> taxRate = GeneratedColumn<double>(
    'tax_rate',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _priceIncludesTaxMeta = const VerificationMeta(
    'priceIncludesTax',
  );
  @override
  late final GeneratedColumn<bool> priceIncludesTax = GeneratedColumn<bool>(
    'price_includes_tax',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("price_includes_tax" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _taxableMeta = const VerificationMeta(
    'taxable',
  );
  @override
  late final GeneratedColumn<double> taxable = GeneratedColumn<double>(
    'taxable',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _cgstMeta = const VerificationMeta('cgst');
  @override
  late final GeneratedColumn<double> cgst = GeneratedColumn<double>(
    'cgst',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _sgstMeta = const VerificationMeta('sgst');
  @override
  late final GeneratedColumn<double> sgst = GeneratedColumn<double>(
    'sgst',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _igstMeta = const VerificationMeta('igst');
  @override
  late final GeneratedColumn<double> igst = GeneratedColumn<double>(
    'igst',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _totalMeta = const VerificationMeta('total');
  @override
  late final GeneratedColumn<double> total = GeneratedColumn<double>(
    'total',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _unitCostMeta = const VerificationMeta(
    'unitCost',
  );
  @override
  late final GeneratedColumn<double> unitCost = GeneratedColumn<double>(
    'unit_cost',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    txnId,
    itemId,
    sortOrder,
    name,
    description,
    hsn,
    unit,
    qty,
    unitFactor,
    rate,
    discountPercent,
    discount,
    taxRate,
    priceIncludesTax,
    taxable,
    cgst,
    sgst,
    igst,
    total,
    unitCost,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'txn_lines';
  @override
  VerificationContext validateIntegrity(
    Insertable<TxnLine> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('txn_id')) {
      context.handle(
        _txnIdMeta,
        txnId.isAcceptableOrUnknown(data['txn_id']!, _txnIdMeta),
      );
    } else if (isInserting) {
      context.missing(_txnIdMeta);
    }
    if (data.containsKey('item_id')) {
      context.handle(
        _itemIdMeta,
        itemId.isAcceptableOrUnknown(data['item_id']!, _itemIdMeta),
      );
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('description')) {
      context.handle(
        _descriptionMeta,
        description.isAcceptableOrUnknown(
          data['description']!,
          _descriptionMeta,
        ),
      );
    }
    if (data.containsKey('hsn')) {
      context.handle(
        _hsnMeta,
        hsn.isAcceptableOrUnknown(data['hsn']!, _hsnMeta),
      );
    }
    if (data.containsKey('unit')) {
      context.handle(
        _unitMeta,
        unit.isAcceptableOrUnknown(data['unit']!, _unitMeta),
      );
    }
    if (data.containsKey('qty')) {
      context.handle(
        _qtyMeta,
        qty.isAcceptableOrUnknown(data['qty']!, _qtyMeta),
      );
    }
    if (data.containsKey('unit_factor')) {
      context.handle(
        _unitFactorMeta,
        unitFactor.isAcceptableOrUnknown(data['unit_factor']!, _unitFactorMeta),
      );
    }
    if (data.containsKey('rate')) {
      context.handle(
        _rateMeta,
        rate.isAcceptableOrUnknown(data['rate']!, _rateMeta),
      );
    }
    if (data.containsKey('discount_percent')) {
      context.handle(
        _discountPercentMeta,
        discountPercent.isAcceptableOrUnknown(
          data['discount_percent']!,
          _discountPercentMeta,
        ),
      );
    }
    if (data.containsKey('discount')) {
      context.handle(
        _discountMeta,
        discount.isAcceptableOrUnknown(data['discount']!, _discountMeta),
      );
    }
    if (data.containsKey('tax_rate')) {
      context.handle(
        _taxRateMeta,
        taxRate.isAcceptableOrUnknown(data['tax_rate']!, _taxRateMeta),
      );
    }
    if (data.containsKey('price_includes_tax')) {
      context.handle(
        _priceIncludesTaxMeta,
        priceIncludesTax.isAcceptableOrUnknown(
          data['price_includes_tax']!,
          _priceIncludesTaxMeta,
        ),
      );
    }
    if (data.containsKey('taxable')) {
      context.handle(
        _taxableMeta,
        taxable.isAcceptableOrUnknown(data['taxable']!, _taxableMeta),
      );
    }
    if (data.containsKey('cgst')) {
      context.handle(
        _cgstMeta,
        cgst.isAcceptableOrUnknown(data['cgst']!, _cgstMeta),
      );
    }
    if (data.containsKey('sgst')) {
      context.handle(
        _sgstMeta,
        sgst.isAcceptableOrUnknown(data['sgst']!, _sgstMeta),
      );
    }
    if (data.containsKey('igst')) {
      context.handle(
        _igstMeta,
        igst.isAcceptableOrUnknown(data['igst']!, _igstMeta),
      );
    }
    if (data.containsKey('total')) {
      context.handle(
        _totalMeta,
        total.isAcceptableOrUnknown(data['total']!, _totalMeta),
      );
    }
    if (data.containsKey('unit_cost')) {
      context.handle(
        _unitCostMeta,
        unitCost.isAcceptableOrUnknown(data['unit_cost']!, _unitCostMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  TxnLine map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TxnLine(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      txnId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}txn_id'],
      )!,
      itemId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}item_id'],
      ),
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      description: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}description'],
      )!,
      hsn: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hsn'],
      )!,
      unit: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}unit'],
      )!,
      qty: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}qty'],
      )!,
      unitFactor: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}unit_factor'],
      )!,
      rate: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}rate'],
      )!,
      discountPercent: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}discount_percent'],
      )!,
      discount: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}discount'],
      )!,
      taxRate: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}tax_rate'],
      )!,
      priceIncludesTax: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}price_includes_tax'],
      )!,
      taxable: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}taxable'],
      )!,
      cgst: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}cgst'],
      )!,
      sgst: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}sgst'],
      )!,
      igst: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}igst'],
      )!,
      total: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}total'],
      )!,
      unitCost: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}unit_cost'],
      ),
    );
  }

  @override
  $TxnLinesTable createAlias(String alias) {
    return $TxnLinesTable(attachedDatabase, alias);
  }
}

class TxnLine extends DataClass implements Insertable<TxnLine> {
  final int id;
  final int txnId;
  final int? itemId;
  final int sortOrder;
  final String name;
  final String description;
  final String hsn;
  final String unit;
  final double qty;

  /// How many of the item's own unit are in one [unit] of this line: 12 for
  /// a BOX of 12 PCS. Stock moves by [qty] times this.
  final double unitFactor;
  final double rate;
  final double discountPercent;
  final double discount;
  final double taxRate;
  final bool priceIncludesTax;
  final double taxable;
  final double cgst;
  final double sgst;
  final double igst;
  final double total;

  /// What one unit of the item cost when this line was saved, so a later
  /// price change doesn't alter past profit. Null on lines saved before
  /// this was kept; those use the item's current purchase price.
  final double? unitCost;
  const TxnLine({
    required this.id,
    required this.txnId,
    this.itemId,
    required this.sortOrder,
    required this.name,
    required this.description,
    required this.hsn,
    required this.unit,
    required this.qty,
    required this.unitFactor,
    required this.rate,
    required this.discountPercent,
    required this.discount,
    required this.taxRate,
    required this.priceIncludesTax,
    required this.taxable,
    required this.cgst,
    required this.sgst,
    required this.igst,
    required this.total,
    this.unitCost,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['txn_id'] = Variable<int>(txnId);
    if (!nullToAbsent || itemId != null) {
      map['item_id'] = Variable<int>(itemId);
    }
    map['sort_order'] = Variable<int>(sortOrder);
    map['name'] = Variable<String>(name);
    map['description'] = Variable<String>(description);
    map['hsn'] = Variable<String>(hsn);
    map['unit'] = Variable<String>(unit);
    map['qty'] = Variable<double>(qty);
    map['unit_factor'] = Variable<double>(unitFactor);
    map['rate'] = Variable<double>(rate);
    map['discount_percent'] = Variable<double>(discountPercent);
    map['discount'] = Variable<double>(discount);
    map['tax_rate'] = Variable<double>(taxRate);
    map['price_includes_tax'] = Variable<bool>(priceIncludesTax);
    map['taxable'] = Variable<double>(taxable);
    map['cgst'] = Variable<double>(cgst);
    map['sgst'] = Variable<double>(sgst);
    map['igst'] = Variable<double>(igst);
    map['total'] = Variable<double>(total);
    if (!nullToAbsent || unitCost != null) {
      map['unit_cost'] = Variable<double>(unitCost);
    }
    return map;
  }

  TxnLinesCompanion toCompanion(bool nullToAbsent) {
    return TxnLinesCompanion(
      id: Value(id),
      txnId: Value(txnId),
      itemId: itemId == null && nullToAbsent
          ? const Value.absent()
          : Value(itemId),
      sortOrder: Value(sortOrder),
      name: Value(name),
      description: Value(description),
      hsn: Value(hsn),
      unit: Value(unit),
      qty: Value(qty),
      unitFactor: Value(unitFactor),
      rate: Value(rate),
      discountPercent: Value(discountPercent),
      discount: Value(discount),
      taxRate: Value(taxRate),
      priceIncludesTax: Value(priceIncludesTax),
      taxable: Value(taxable),
      cgst: Value(cgst),
      sgst: Value(sgst),
      igst: Value(igst),
      total: Value(total),
      unitCost: unitCost == null && nullToAbsent
          ? const Value.absent()
          : Value(unitCost),
    );
  }

  factory TxnLine.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TxnLine(
      id: serializer.fromJson<int>(json['id']),
      txnId: serializer.fromJson<int>(json['txnId']),
      itemId: serializer.fromJson<int?>(json['itemId']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      name: serializer.fromJson<String>(json['name']),
      description: serializer.fromJson<String>(json['description']),
      hsn: serializer.fromJson<String>(json['hsn']),
      unit: serializer.fromJson<String>(json['unit']),
      qty: serializer.fromJson<double>(json['qty']),
      unitFactor: serializer.fromJson<double>(json['unitFactor']),
      rate: serializer.fromJson<double>(json['rate']),
      discountPercent: serializer.fromJson<double>(json['discountPercent']),
      discount: serializer.fromJson<double>(json['discount']),
      taxRate: serializer.fromJson<double>(json['taxRate']),
      priceIncludesTax: serializer.fromJson<bool>(json['priceIncludesTax']),
      taxable: serializer.fromJson<double>(json['taxable']),
      cgst: serializer.fromJson<double>(json['cgst']),
      sgst: serializer.fromJson<double>(json['sgst']),
      igst: serializer.fromJson<double>(json['igst']),
      total: serializer.fromJson<double>(json['total']),
      unitCost: serializer.fromJson<double?>(json['unitCost']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'txnId': serializer.toJson<int>(txnId),
      'itemId': serializer.toJson<int?>(itemId),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'name': serializer.toJson<String>(name),
      'description': serializer.toJson<String>(description),
      'hsn': serializer.toJson<String>(hsn),
      'unit': serializer.toJson<String>(unit),
      'qty': serializer.toJson<double>(qty),
      'unitFactor': serializer.toJson<double>(unitFactor),
      'rate': serializer.toJson<double>(rate),
      'discountPercent': serializer.toJson<double>(discountPercent),
      'discount': serializer.toJson<double>(discount),
      'taxRate': serializer.toJson<double>(taxRate),
      'priceIncludesTax': serializer.toJson<bool>(priceIncludesTax),
      'taxable': serializer.toJson<double>(taxable),
      'cgst': serializer.toJson<double>(cgst),
      'sgst': serializer.toJson<double>(sgst),
      'igst': serializer.toJson<double>(igst),
      'total': serializer.toJson<double>(total),
      'unitCost': serializer.toJson<double?>(unitCost),
    };
  }

  TxnLine copyWith({
    int? id,
    int? txnId,
    Value<int?> itemId = const Value.absent(),
    int? sortOrder,
    String? name,
    String? description,
    String? hsn,
    String? unit,
    double? qty,
    double? unitFactor,
    double? rate,
    double? discountPercent,
    double? discount,
    double? taxRate,
    bool? priceIncludesTax,
    double? taxable,
    double? cgst,
    double? sgst,
    double? igst,
    double? total,
    Value<double?> unitCost = const Value.absent(),
  }) => TxnLine(
    id: id ?? this.id,
    txnId: txnId ?? this.txnId,
    itemId: itemId.present ? itemId.value : this.itemId,
    sortOrder: sortOrder ?? this.sortOrder,
    name: name ?? this.name,
    description: description ?? this.description,
    hsn: hsn ?? this.hsn,
    unit: unit ?? this.unit,
    qty: qty ?? this.qty,
    unitFactor: unitFactor ?? this.unitFactor,
    rate: rate ?? this.rate,
    discountPercent: discountPercent ?? this.discountPercent,
    discount: discount ?? this.discount,
    taxRate: taxRate ?? this.taxRate,
    priceIncludesTax: priceIncludesTax ?? this.priceIncludesTax,
    taxable: taxable ?? this.taxable,
    cgst: cgst ?? this.cgst,
    sgst: sgst ?? this.sgst,
    igst: igst ?? this.igst,
    total: total ?? this.total,
    unitCost: unitCost.present ? unitCost.value : this.unitCost,
  );
  TxnLine copyWithCompanion(TxnLinesCompanion data) {
    return TxnLine(
      id: data.id.present ? data.id.value : this.id,
      txnId: data.txnId.present ? data.txnId.value : this.txnId,
      itemId: data.itemId.present ? data.itemId.value : this.itemId,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      name: data.name.present ? data.name.value : this.name,
      description: data.description.present
          ? data.description.value
          : this.description,
      hsn: data.hsn.present ? data.hsn.value : this.hsn,
      unit: data.unit.present ? data.unit.value : this.unit,
      qty: data.qty.present ? data.qty.value : this.qty,
      unitFactor: data.unitFactor.present
          ? data.unitFactor.value
          : this.unitFactor,
      rate: data.rate.present ? data.rate.value : this.rate,
      discountPercent: data.discountPercent.present
          ? data.discountPercent.value
          : this.discountPercent,
      discount: data.discount.present ? data.discount.value : this.discount,
      taxRate: data.taxRate.present ? data.taxRate.value : this.taxRate,
      priceIncludesTax: data.priceIncludesTax.present
          ? data.priceIncludesTax.value
          : this.priceIncludesTax,
      taxable: data.taxable.present ? data.taxable.value : this.taxable,
      cgst: data.cgst.present ? data.cgst.value : this.cgst,
      sgst: data.sgst.present ? data.sgst.value : this.sgst,
      igst: data.igst.present ? data.igst.value : this.igst,
      total: data.total.present ? data.total.value : this.total,
      unitCost: data.unitCost.present ? data.unitCost.value : this.unitCost,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TxnLine(')
          ..write('id: $id, ')
          ..write('txnId: $txnId, ')
          ..write('itemId: $itemId, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('name: $name, ')
          ..write('description: $description, ')
          ..write('hsn: $hsn, ')
          ..write('unit: $unit, ')
          ..write('qty: $qty, ')
          ..write('unitFactor: $unitFactor, ')
          ..write('rate: $rate, ')
          ..write('discountPercent: $discountPercent, ')
          ..write('discount: $discount, ')
          ..write('taxRate: $taxRate, ')
          ..write('priceIncludesTax: $priceIncludesTax, ')
          ..write('taxable: $taxable, ')
          ..write('cgst: $cgst, ')
          ..write('sgst: $sgst, ')
          ..write('igst: $igst, ')
          ..write('total: $total, ')
          ..write('unitCost: $unitCost')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    txnId,
    itemId,
    sortOrder,
    name,
    description,
    hsn,
    unit,
    qty,
    unitFactor,
    rate,
    discountPercent,
    discount,
    taxRate,
    priceIncludesTax,
    taxable,
    cgst,
    sgst,
    igst,
    total,
    unitCost,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TxnLine &&
          other.id == this.id &&
          other.txnId == this.txnId &&
          other.itemId == this.itemId &&
          other.sortOrder == this.sortOrder &&
          other.name == this.name &&
          other.description == this.description &&
          other.hsn == this.hsn &&
          other.unit == this.unit &&
          other.qty == this.qty &&
          other.unitFactor == this.unitFactor &&
          other.rate == this.rate &&
          other.discountPercent == this.discountPercent &&
          other.discount == this.discount &&
          other.taxRate == this.taxRate &&
          other.priceIncludesTax == this.priceIncludesTax &&
          other.taxable == this.taxable &&
          other.cgst == this.cgst &&
          other.sgst == this.sgst &&
          other.igst == this.igst &&
          other.total == this.total &&
          other.unitCost == this.unitCost);
}

class TxnLinesCompanion extends UpdateCompanion<TxnLine> {
  final Value<int> id;
  final Value<int> txnId;
  final Value<int?> itemId;
  final Value<int> sortOrder;
  final Value<String> name;
  final Value<String> description;
  final Value<String> hsn;
  final Value<String> unit;
  final Value<double> qty;
  final Value<double> unitFactor;
  final Value<double> rate;
  final Value<double> discountPercent;
  final Value<double> discount;
  final Value<double> taxRate;
  final Value<bool> priceIncludesTax;
  final Value<double> taxable;
  final Value<double> cgst;
  final Value<double> sgst;
  final Value<double> igst;
  final Value<double> total;
  final Value<double?> unitCost;
  const TxnLinesCompanion({
    this.id = const Value.absent(),
    this.txnId = const Value.absent(),
    this.itemId = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.name = const Value.absent(),
    this.description = const Value.absent(),
    this.hsn = const Value.absent(),
    this.unit = const Value.absent(),
    this.qty = const Value.absent(),
    this.unitFactor = const Value.absent(),
    this.rate = const Value.absent(),
    this.discountPercent = const Value.absent(),
    this.discount = const Value.absent(),
    this.taxRate = const Value.absent(),
    this.priceIncludesTax = const Value.absent(),
    this.taxable = const Value.absent(),
    this.cgst = const Value.absent(),
    this.sgst = const Value.absent(),
    this.igst = const Value.absent(),
    this.total = const Value.absent(),
    this.unitCost = const Value.absent(),
  });
  TxnLinesCompanion.insert({
    this.id = const Value.absent(),
    required int txnId,
    this.itemId = const Value.absent(),
    this.sortOrder = const Value.absent(),
    required String name,
    this.description = const Value.absent(),
    this.hsn = const Value.absent(),
    this.unit = const Value.absent(),
    this.qty = const Value.absent(),
    this.unitFactor = const Value.absent(),
    this.rate = const Value.absent(),
    this.discountPercent = const Value.absent(),
    this.discount = const Value.absent(),
    this.taxRate = const Value.absent(),
    this.priceIncludesTax = const Value.absent(),
    this.taxable = const Value.absent(),
    this.cgst = const Value.absent(),
    this.sgst = const Value.absent(),
    this.igst = const Value.absent(),
    this.total = const Value.absent(),
    this.unitCost = const Value.absent(),
  }) : txnId = Value(txnId),
       name = Value(name);
  static Insertable<TxnLine> custom({
    Expression<int>? id,
    Expression<int>? txnId,
    Expression<int>? itemId,
    Expression<int>? sortOrder,
    Expression<String>? name,
    Expression<String>? description,
    Expression<String>? hsn,
    Expression<String>? unit,
    Expression<double>? qty,
    Expression<double>? unitFactor,
    Expression<double>? rate,
    Expression<double>? discountPercent,
    Expression<double>? discount,
    Expression<double>? taxRate,
    Expression<bool>? priceIncludesTax,
    Expression<double>? taxable,
    Expression<double>? cgst,
    Expression<double>? sgst,
    Expression<double>? igst,
    Expression<double>? total,
    Expression<double>? unitCost,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (txnId != null) 'txn_id': txnId,
      if (itemId != null) 'item_id': itemId,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (name != null) 'name': name,
      if (description != null) 'description': description,
      if (hsn != null) 'hsn': hsn,
      if (unit != null) 'unit': unit,
      if (qty != null) 'qty': qty,
      if (unitFactor != null) 'unit_factor': unitFactor,
      if (rate != null) 'rate': rate,
      if (discountPercent != null) 'discount_percent': discountPercent,
      if (discount != null) 'discount': discount,
      if (taxRate != null) 'tax_rate': taxRate,
      if (priceIncludesTax != null) 'price_includes_tax': priceIncludesTax,
      if (taxable != null) 'taxable': taxable,
      if (cgst != null) 'cgst': cgst,
      if (sgst != null) 'sgst': sgst,
      if (igst != null) 'igst': igst,
      if (total != null) 'total': total,
      if (unitCost != null) 'unit_cost': unitCost,
    });
  }

  TxnLinesCompanion copyWith({
    Value<int>? id,
    Value<int>? txnId,
    Value<int?>? itemId,
    Value<int>? sortOrder,
    Value<String>? name,
    Value<String>? description,
    Value<String>? hsn,
    Value<String>? unit,
    Value<double>? qty,
    Value<double>? unitFactor,
    Value<double>? rate,
    Value<double>? discountPercent,
    Value<double>? discount,
    Value<double>? taxRate,
    Value<bool>? priceIncludesTax,
    Value<double>? taxable,
    Value<double>? cgst,
    Value<double>? sgst,
    Value<double>? igst,
    Value<double>? total,
    Value<double?>? unitCost,
  }) {
    return TxnLinesCompanion(
      id: id ?? this.id,
      txnId: txnId ?? this.txnId,
      itemId: itemId ?? this.itemId,
      sortOrder: sortOrder ?? this.sortOrder,
      name: name ?? this.name,
      description: description ?? this.description,
      hsn: hsn ?? this.hsn,
      unit: unit ?? this.unit,
      qty: qty ?? this.qty,
      unitFactor: unitFactor ?? this.unitFactor,
      rate: rate ?? this.rate,
      discountPercent: discountPercent ?? this.discountPercent,
      discount: discount ?? this.discount,
      taxRate: taxRate ?? this.taxRate,
      priceIncludesTax: priceIncludesTax ?? this.priceIncludesTax,
      taxable: taxable ?? this.taxable,
      cgst: cgst ?? this.cgst,
      sgst: sgst ?? this.sgst,
      igst: igst ?? this.igst,
      total: total ?? this.total,
      unitCost: unitCost ?? this.unitCost,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (txnId.present) {
      map['txn_id'] = Variable<int>(txnId.value);
    }
    if (itemId.present) {
      map['item_id'] = Variable<int>(itemId.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (description.present) {
      map['description'] = Variable<String>(description.value);
    }
    if (hsn.present) {
      map['hsn'] = Variable<String>(hsn.value);
    }
    if (unit.present) {
      map['unit'] = Variable<String>(unit.value);
    }
    if (qty.present) {
      map['qty'] = Variable<double>(qty.value);
    }
    if (unitFactor.present) {
      map['unit_factor'] = Variable<double>(unitFactor.value);
    }
    if (rate.present) {
      map['rate'] = Variable<double>(rate.value);
    }
    if (discountPercent.present) {
      map['discount_percent'] = Variable<double>(discountPercent.value);
    }
    if (discount.present) {
      map['discount'] = Variable<double>(discount.value);
    }
    if (taxRate.present) {
      map['tax_rate'] = Variable<double>(taxRate.value);
    }
    if (priceIncludesTax.present) {
      map['price_includes_tax'] = Variable<bool>(priceIncludesTax.value);
    }
    if (taxable.present) {
      map['taxable'] = Variable<double>(taxable.value);
    }
    if (cgst.present) {
      map['cgst'] = Variable<double>(cgst.value);
    }
    if (sgst.present) {
      map['sgst'] = Variable<double>(sgst.value);
    }
    if (igst.present) {
      map['igst'] = Variable<double>(igst.value);
    }
    if (total.present) {
      map['total'] = Variable<double>(total.value);
    }
    if (unitCost.present) {
      map['unit_cost'] = Variable<double>(unitCost.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TxnLinesCompanion(')
          ..write('id: $id, ')
          ..write('txnId: $txnId, ')
          ..write('itemId: $itemId, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('name: $name, ')
          ..write('description: $description, ')
          ..write('hsn: $hsn, ')
          ..write('unit: $unit, ')
          ..write('qty: $qty, ')
          ..write('unitFactor: $unitFactor, ')
          ..write('rate: $rate, ')
          ..write('discountPercent: $discountPercent, ')
          ..write('discount: $discount, ')
          ..write('taxRate: $taxRate, ')
          ..write('priceIncludesTax: $priceIncludesTax, ')
          ..write('taxable: $taxable, ')
          ..write('cgst: $cgst, ')
          ..write('sgst: $sgst, ')
          ..write('igst: $igst, ')
          ..write('total: $total, ')
          ..write('unitCost: $unitCost')
          ..write(')'))
        .toString();
  }
}

class $TxnHistoryTable extends TxnHistory
    with TableInfo<$TxnHistoryTable, TxnEvent> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TxnHistoryTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _txnIdMeta = const VerificationMeta('txnId');
  @override
  late final GeneratedColumn<int> txnId = GeneratedColumn<int>(
    'txn_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES txns (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _atMeta = const VerificationMeta('at');
  @override
  late final GeneratedColumn<DateTime> at = GeneratedColumn<DateTime>(
    'at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _actionMeta = const VerificationMeta('action');
  @override
  late final GeneratedColumn<String> action = GeneratedColumn<String>(
    'action',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _detailMeta = const VerificationMeta('detail');
  @override
  late final GeneratedColumn<String> detail = GeneratedColumn<String>(
    'detail',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _byUserMeta = const VerificationMeta('byUser');
  @override
  late final GeneratedColumn<String> byUser = GeneratedColumn<String>(
    'by_user',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  @override
  List<GeneratedColumn> get $columns => [id, txnId, at, action, detail, byUser];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'txn_history';
  @override
  VerificationContext validateIntegrity(
    Insertable<TxnEvent> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('txn_id')) {
      context.handle(
        _txnIdMeta,
        txnId.isAcceptableOrUnknown(data['txn_id']!, _txnIdMeta),
      );
    } else if (isInserting) {
      context.missing(_txnIdMeta);
    }
    if (data.containsKey('at')) {
      context.handle(_atMeta, at.isAcceptableOrUnknown(data['at']!, _atMeta));
    } else if (isInserting) {
      context.missing(_atMeta);
    }
    if (data.containsKey('action')) {
      context.handle(
        _actionMeta,
        action.isAcceptableOrUnknown(data['action']!, _actionMeta),
      );
    } else if (isInserting) {
      context.missing(_actionMeta);
    }
    if (data.containsKey('detail')) {
      context.handle(
        _detailMeta,
        detail.isAcceptableOrUnknown(data['detail']!, _detailMeta),
      );
    }
    if (data.containsKey('by_user')) {
      context.handle(
        _byUserMeta,
        byUser.isAcceptableOrUnknown(data['by_user']!, _byUserMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  TxnEvent map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TxnEvent(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      txnId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}txn_id'],
      )!,
      at: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}at'],
      )!,
      action: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}action'],
      )!,
      detail: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}detail'],
      )!,
      byUser: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}by_user'],
      )!,
    );
  }

  @override
  $TxnHistoryTable createAlias(String alias) {
    return $TxnHistoryTable(attachedDatabase, alias);
  }
}

class TxnEvent extends DataClass implements Insertable<TxnEvent> {
  final int id;
  final int txnId;
  final DateTime at;
  final String action;

  /// What changed, in words. Empty when the action says it all.
  final String detail;

  /// Signed-in account that did it; empty when nobody was signed in.
  final String byUser;
  const TxnEvent({
    required this.id,
    required this.txnId,
    required this.at,
    required this.action,
    required this.detail,
    required this.byUser,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['txn_id'] = Variable<int>(txnId);
    map['at'] = Variable<DateTime>(at);
    map['action'] = Variable<String>(action);
    map['detail'] = Variable<String>(detail);
    map['by_user'] = Variable<String>(byUser);
    return map;
  }

  TxnHistoryCompanion toCompanion(bool nullToAbsent) {
    return TxnHistoryCompanion(
      id: Value(id),
      txnId: Value(txnId),
      at: Value(at),
      action: Value(action),
      detail: Value(detail),
      byUser: Value(byUser),
    );
  }

  factory TxnEvent.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TxnEvent(
      id: serializer.fromJson<int>(json['id']),
      txnId: serializer.fromJson<int>(json['txnId']),
      at: serializer.fromJson<DateTime>(json['at']),
      action: serializer.fromJson<String>(json['action']),
      detail: serializer.fromJson<String>(json['detail']),
      byUser: serializer.fromJson<String>(json['byUser']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'txnId': serializer.toJson<int>(txnId),
      'at': serializer.toJson<DateTime>(at),
      'action': serializer.toJson<String>(action),
      'detail': serializer.toJson<String>(detail),
      'byUser': serializer.toJson<String>(byUser),
    };
  }

  TxnEvent copyWith({
    int? id,
    int? txnId,
    DateTime? at,
    String? action,
    String? detail,
    String? byUser,
  }) => TxnEvent(
    id: id ?? this.id,
    txnId: txnId ?? this.txnId,
    at: at ?? this.at,
    action: action ?? this.action,
    detail: detail ?? this.detail,
    byUser: byUser ?? this.byUser,
  );
  TxnEvent copyWithCompanion(TxnHistoryCompanion data) {
    return TxnEvent(
      id: data.id.present ? data.id.value : this.id,
      txnId: data.txnId.present ? data.txnId.value : this.txnId,
      at: data.at.present ? data.at.value : this.at,
      action: data.action.present ? data.action.value : this.action,
      detail: data.detail.present ? data.detail.value : this.detail,
      byUser: data.byUser.present ? data.byUser.value : this.byUser,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TxnEvent(')
          ..write('id: $id, ')
          ..write('txnId: $txnId, ')
          ..write('at: $at, ')
          ..write('action: $action, ')
          ..write('detail: $detail, ')
          ..write('byUser: $byUser')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, txnId, at, action, detail, byUser);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TxnEvent &&
          other.id == this.id &&
          other.txnId == this.txnId &&
          other.at == this.at &&
          other.action == this.action &&
          other.detail == this.detail &&
          other.byUser == this.byUser);
}

class TxnHistoryCompanion extends UpdateCompanion<TxnEvent> {
  final Value<int> id;
  final Value<int> txnId;
  final Value<DateTime> at;
  final Value<String> action;
  final Value<String> detail;
  final Value<String> byUser;
  const TxnHistoryCompanion({
    this.id = const Value.absent(),
    this.txnId = const Value.absent(),
    this.at = const Value.absent(),
    this.action = const Value.absent(),
    this.detail = const Value.absent(),
    this.byUser = const Value.absent(),
  });
  TxnHistoryCompanion.insert({
    this.id = const Value.absent(),
    required int txnId,
    required DateTime at,
    required String action,
    this.detail = const Value.absent(),
    this.byUser = const Value.absent(),
  }) : txnId = Value(txnId),
       at = Value(at),
       action = Value(action);
  static Insertable<TxnEvent> custom({
    Expression<int>? id,
    Expression<int>? txnId,
    Expression<DateTime>? at,
    Expression<String>? action,
    Expression<String>? detail,
    Expression<String>? byUser,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (txnId != null) 'txn_id': txnId,
      if (at != null) 'at': at,
      if (action != null) 'action': action,
      if (detail != null) 'detail': detail,
      if (byUser != null) 'by_user': byUser,
    });
  }

  TxnHistoryCompanion copyWith({
    Value<int>? id,
    Value<int>? txnId,
    Value<DateTime>? at,
    Value<String>? action,
    Value<String>? detail,
    Value<String>? byUser,
  }) {
    return TxnHistoryCompanion(
      id: id ?? this.id,
      txnId: txnId ?? this.txnId,
      at: at ?? this.at,
      action: action ?? this.action,
      detail: detail ?? this.detail,
      byUser: byUser ?? this.byUser,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (txnId.present) {
      map['txn_id'] = Variable<int>(txnId.value);
    }
    if (at.present) {
      map['at'] = Variable<DateTime>(at.value);
    }
    if (action.present) {
      map['action'] = Variable<String>(action.value);
    }
    if (detail.present) {
      map['detail'] = Variable<String>(detail.value);
    }
    if (byUser.present) {
      map['by_user'] = Variable<String>(byUser.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TxnHistoryCompanion(')
          ..write('id: $id, ')
          ..write('txnId: $txnId, ')
          ..write('at: $at, ')
          ..write('action: $action, ')
          ..write('detail: $detail, ')
          ..write('byUser: $byUser')
          ..write(')'))
        .toString();
  }
}

class $SettlementsTable extends Settlements
    with TableInfo<$SettlementsTable, Settlement> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SettlementsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _sourceIdMeta = const VerificationMeta(
    'sourceId',
  );
  @override
  late final GeneratedColumn<int> sourceId = GeneratedColumn<int>(
    'source_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES txns (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _docIdMeta = const VerificationMeta('docId');
  @override
  late final GeneratedColumn<int> docId = GeneratedColumn<int>(
    'doc_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES txns (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _amountMeta = const VerificationMeta('amount');
  @override
  late final GeneratedColumn<double> amount = GeneratedColumn<double>(
    'amount',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [id, sourceId, docId, amount];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'settlements';
  @override
  VerificationContext validateIntegrity(
    Insertable<Settlement> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('source_id')) {
      context.handle(
        _sourceIdMeta,
        sourceId.isAcceptableOrUnknown(data['source_id']!, _sourceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceIdMeta);
    }
    if (data.containsKey('doc_id')) {
      context.handle(
        _docIdMeta,
        docId.isAcceptableOrUnknown(data['doc_id']!, _docIdMeta),
      );
    }
    if (data.containsKey('amount')) {
      context.handle(
        _amountMeta,
        amount.isAcceptableOrUnknown(data['amount']!, _amountMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Settlement map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Settlement(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      sourceId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}source_id'],
      )!,
      docId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}doc_id'],
      ),
      amount: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}amount'],
      )!,
    );
  }

  @override
  $SettlementsTable createAlias(String alias) {
    return $SettlementsTable(attachedDatabase, alias);
  }
}

class Settlement extends DataClass implements Insertable<Settlement> {
  final int id;
  final int sourceId;

  /// Null for the party's opening balance.
  final int? docId;
  final double amount;
  const Settlement({
    required this.id,
    required this.sourceId,
    this.docId,
    required this.amount,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['source_id'] = Variable<int>(sourceId);
    if (!nullToAbsent || docId != null) {
      map['doc_id'] = Variable<int>(docId);
    }
    map['amount'] = Variable<double>(amount);
    return map;
  }

  SettlementsCompanion toCompanion(bool nullToAbsent) {
    return SettlementsCompanion(
      id: Value(id),
      sourceId: Value(sourceId),
      docId: docId == null && nullToAbsent
          ? const Value.absent()
          : Value(docId),
      amount: Value(amount),
    );
  }

  factory Settlement.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Settlement(
      id: serializer.fromJson<int>(json['id']),
      sourceId: serializer.fromJson<int>(json['sourceId']),
      docId: serializer.fromJson<int?>(json['docId']),
      amount: serializer.fromJson<double>(json['amount']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'sourceId': serializer.toJson<int>(sourceId),
      'docId': serializer.toJson<int?>(docId),
      'amount': serializer.toJson<double>(amount),
    };
  }

  Settlement copyWith({
    int? id,
    int? sourceId,
    Value<int?> docId = const Value.absent(),
    double? amount,
  }) => Settlement(
    id: id ?? this.id,
    sourceId: sourceId ?? this.sourceId,
    docId: docId.present ? docId.value : this.docId,
    amount: amount ?? this.amount,
  );
  Settlement copyWithCompanion(SettlementsCompanion data) {
    return Settlement(
      id: data.id.present ? data.id.value : this.id,
      sourceId: data.sourceId.present ? data.sourceId.value : this.sourceId,
      docId: data.docId.present ? data.docId.value : this.docId,
      amount: data.amount.present ? data.amount.value : this.amount,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Settlement(')
          ..write('id: $id, ')
          ..write('sourceId: $sourceId, ')
          ..write('docId: $docId, ')
          ..write('amount: $amount')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, sourceId, docId, amount);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Settlement &&
          other.id == this.id &&
          other.sourceId == this.sourceId &&
          other.docId == this.docId &&
          other.amount == this.amount);
}

class SettlementsCompanion extends UpdateCompanion<Settlement> {
  final Value<int> id;
  final Value<int> sourceId;
  final Value<int?> docId;
  final Value<double> amount;
  const SettlementsCompanion({
    this.id = const Value.absent(),
    this.sourceId = const Value.absent(),
    this.docId = const Value.absent(),
    this.amount = const Value.absent(),
  });
  SettlementsCompanion.insert({
    this.id = const Value.absent(),
    required int sourceId,
    this.docId = const Value.absent(),
    this.amount = const Value.absent(),
  }) : sourceId = Value(sourceId);
  static Insertable<Settlement> custom({
    Expression<int>? id,
    Expression<int>? sourceId,
    Expression<int>? docId,
    Expression<double>? amount,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (sourceId != null) 'source_id': sourceId,
      if (docId != null) 'doc_id': docId,
      if (amount != null) 'amount': amount,
    });
  }

  SettlementsCompanion copyWith({
    Value<int>? id,
    Value<int>? sourceId,
    Value<int?>? docId,
    Value<double>? amount,
  }) {
    return SettlementsCompanion(
      id: id ?? this.id,
      sourceId: sourceId ?? this.sourceId,
      docId: docId ?? this.docId,
      amount: amount ?? this.amount,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (sourceId.present) {
      map['source_id'] = Variable<int>(sourceId.value);
    }
    if (docId.present) {
      map['doc_id'] = Variable<int>(docId.value);
    }
    if (amount.present) {
      map['amount'] = Variable<double>(amount.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SettlementsCompanion(')
          ..write('id: $id, ')
          ..write('sourceId: $sourceId, ')
          ..write('docId: $docId, ')
          ..write('amount: $amount')
          ..write(')'))
        .toString();
  }
}

class $StockAdjustmentsTable extends StockAdjustments
    with TableInfo<$StockAdjustmentsTable, StockAdjustment> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StockAdjustmentsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _itemIdMeta = const VerificationMeta('itemId');
  @override
  late final GeneratedColumn<int> itemId = GeneratedColumn<int>(
    'item_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _dateMeta = const VerificationMeta('date');
  @override
  late final GeneratedColumn<DateTime> date = GeneratedColumn<DateTime>(
    'date',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _qtyMeta = const VerificationMeta('qty');
  @override
  late final GeneratedColumn<double> qty = GeneratedColumn<double>(
    'qty',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  @override
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  @override
  List<GeneratedColumn> get $columns => [id, itemId, date, qty, note];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'stock_adjustments';
  @override
  VerificationContext validateIntegrity(
    Insertable<StockAdjustment> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('item_id')) {
      context.handle(
        _itemIdMeta,
        itemId.isAcceptableOrUnknown(data['item_id']!, _itemIdMeta),
      );
    } else if (isInserting) {
      context.missing(_itemIdMeta);
    }
    if (data.containsKey('date')) {
      context.handle(
        _dateMeta,
        date.isAcceptableOrUnknown(data['date']!, _dateMeta),
      );
    } else if (isInserting) {
      context.missing(_dateMeta);
    }
    if (data.containsKey('qty')) {
      context.handle(
        _qtyMeta,
        qty.isAcceptableOrUnknown(data['qty']!, _qtyMeta),
      );
    } else if (isInserting) {
      context.missing(_qtyMeta);
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  StockAdjustment map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StockAdjustment(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      itemId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}item_id'],
      )!,
      date: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}date'],
      )!,
      qty: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}qty'],
      )!,
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      )!,
    );
  }

  @override
  $StockAdjustmentsTable createAlias(String alias) {
    return $StockAdjustmentsTable(attachedDatabase, alias);
  }
}

class StockAdjustment extends DataClass implements Insertable<StockAdjustment> {
  final int id;
  final int itemId;
  final DateTime date;

  /// Signed quantity: positive adds stock, negative removes it.
  final double qty;
  final String note;
  const StockAdjustment({
    required this.id,
    required this.itemId,
    required this.date,
    required this.qty,
    required this.note,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['item_id'] = Variable<int>(itemId);
    map['date'] = Variable<DateTime>(date);
    map['qty'] = Variable<double>(qty);
    map['note'] = Variable<String>(note);
    return map;
  }

  StockAdjustmentsCompanion toCompanion(bool nullToAbsent) {
    return StockAdjustmentsCompanion(
      id: Value(id),
      itemId: Value(itemId),
      date: Value(date),
      qty: Value(qty),
      note: Value(note),
    );
  }

  factory StockAdjustment.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StockAdjustment(
      id: serializer.fromJson<int>(json['id']),
      itemId: serializer.fromJson<int>(json['itemId']),
      date: serializer.fromJson<DateTime>(json['date']),
      qty: serializer.fromJson<double>(json['qty']),
      note: serializer.fromJson<String>(json['note']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'itemId': serializer.toJson<int>(itemId),
      'date': serializer.toJson<DateTime>(date),
      'qty': serializer.toJson<double>(qty),
      'note': serializer.toJson<String>(note),
    };
  }

  StockAdjustment copyWith({
    int? id,
    int? itemId,
    DateTime? date,
    double? qty,
    String? note,
  }) => StockAdjustment(
    id: id ?? this.id,
    itemId: itemId ?? this.itemId,
    date: date ?? this.date,
    qty: qty ?? this.qty,
    note: note ?? this.note,
  );
  StockAdjustment copyWithCompanion(StockAdjustmentsCompanion data) {
    return StockAdjustment(
      id: data.id.present ? data.id.value : this.id,
      itemId: data.itemId.present ? data.itemId.value : this.itemId,
      date: data.date.present ? data.date.value : this.date,
      qty: data.qty.present ? data.qty.value : this.qty,
      note: data.note.present ? data.note.value : this.note,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StockAdjustment(')
          ..write('id: $id, ')
          ..write('itemId: $itemId, ')
          ..write('date: $date, ')
          ..write('qty: $qty, ')
          ..write('note: $note')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, itemId, date, qty, note);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StockAdjustment &&
          other.id == this.id &&
          other.itemId == this.itemId &&
          other.date == this.date &&
          other.qty == this.qty &&
          other.note == this.note);
}

class StockAdjustmentsCompanion extends UpdateCompanion<StockAdjustment> {
  final Value<int> id;
  final Value<int> itemId;
  final Value<DateTime> date;
  final Value<double> qty;
  final Value<String> note;
  const StockAdjustmentsCompanion({
    this.id = const Value.absent(),
    this.itemId = const Value.absent(),
    this.date = const Value.absent(),
    this.qty = const Value.absent(),
    this.note = const Value.absent(),
  });
  StockAdjustmentsCompanion.insert({
    this.id = const Value.absent(),
    required int itemId,
    required DateTime date,
    required double qty,
    this.note = const Value.absent(),
  }) : itemId = Value(itemId),
       date = Value(date),
       qty = Value(qty);
  static Insertable<StockAdjustment> custom({
    Expression<int>? id,
    Expression<int>? itemId,
    Expression<DateTime>? date,
    Expression<double>? qty,
    Expression<String>? note,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (itemId != null) 'item_id': itemId,
      if (date != null) 'date': date,
      if (qty != null) 'qty': qty,
      if (note != null) 'note': note,
    });
  }

  StockAdjustmentsCompanion copyWith({
    Value<int>? id,
    Value<int>? itemId,
    Value<DateTime>? date,
    Value<double>? qty,
    Value<String>? note,
  }) {
    return StockAdjustmentsCompanion(
      id: id ?? this.id,
      itemId: itemId ?? this.itemId,
      date: date ?? this.date,
      qty: qty ?? this.qty,
      note: note ?? this.note,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (itemId.present) {
      map['item_id'] = Variable<int>(itemId.value);
    }
    if (date.present) {
      map['date'] = Variable<DateTime>(date.value);
    }
    if (qty.present) {
      map['qty'] = Variable<double>(qty.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StockAdjustmentsCompanion(')
          ..write('id: $id, ')
          ..write('itemId: $itemId, ')
          ..write('date: $date, ')
          ..write('qty: $qty, ')
          ..write('note: $note')
          ..write(')'))
        .toString();
  }
}

class $AppSettingsTable extends AppSettings
    with TableInfo<$AppSettingsTable, AppSetting> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AppSettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'app_settings';
  @override
  VerificationContext validateIntegrity(
    Insertable<AppSetting> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  AppSetting map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AppSetting(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
    );
  }

  @override
  $AppSettingsTable createAlias(String alias) {
    return $AppSettingsTable(attachedDatabase, alias);
  }
}

class AppSetting extends DataClass implements Insertable<AppSetting> {
  final String key;
  final String value;
  const AppSetting({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  AppSettingsCompanion toCompanion(bool nullToAbsent) {
    return AppSettingsCompanion(key: Value(key), value: Value(value));
  }

  factory AppSetting.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AppSetting(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  AppSetting copyWith({String? key, String? value}) =>
      AppSetting(key: key ?? this.key, value: value ?? this.value);
  AppSetting copyWithCompanion(AppSettingsCompanion data) {
    return AppSetting(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AppSetting(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AppSetting &&
          other.key == this.key &&
          other.value == this.value);
}

class AppSettingsCompanion extends UpdateCompanion<AppSetting> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const AppSettingsCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AppSettingsCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value);
  static Insertable<AppSetting> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AppSettingsCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? rowid,
  }) {
    return AppSettingsCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AppSettingsCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  late final $PartiesTable parties = $PartiesTable(this);
  late final $ItemsTable items = $ItemsTable(this);
  late final $AccountsTable accounts = $AccountsTable(this);
  late final $TxnsTable txns = $TxnsTable(this);
  late final $TxnLinesTable txnLines = $TxnLinesTable(this);
  late final $TxnHistoryTable txnHistory = $TxnHistoryTable(this);
  late final $SettlementsTable settlements = $SettlementsTable(this);
  late final $StockAdjustmentsTable stockAdjustments = $StockAdjustmentsTable(
    this,
  );
  late final $AppSettingsTable appSettings = $AppSettingsTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    parties,
    items,
    accounts,
    txns,
    txnLines,
    txnHistory,
    settlements,
    stockAdjustments,
    appSettings,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'txns',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('txn_lines', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'txns',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('txn_history', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'txns',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('settlements', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'txns',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('settlements', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('stock_adjustments', kind: UpdateKind.delete)],
    ),
  ]);
}
