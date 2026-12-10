import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/txn_type.dart';

/// Icon for a document type. Shared across all areas.
IconData iconFor(TxnType t) => switch (t) {
      TxnType.saleInvoice => Icons.receipt_long_rounded,
      TxnType.estimate => Icons.request_quote_rounded,
      TxnType.deliveryChallan => Icons.local_shipping_rounded,
      TxnType.saleReturn => Icons.assignment_return_rounded,
      TxnType.paymentIn => Icons.south_west_rounded,
      TxnType.purchaseBill => Icons.shopping_bag_rounded,
      TxnType.purchaseOrder => Icons.assignment_rounded,
      TxnType.purchaseReturn => Icons.keyboard_return_rounded,
      TxnType.paymentOut => Icons.north_east_rounded,
      TxnType.expense => Icons.account_balance_wallet_rounded,
      TxnType.otherIncome => Icons.savings_rounded,
      TxnType.transfer => Icons.swap_horiz_rounded,
    };

/// Accent colour for a document type. Shared across all areas.
Color colorFor(TxnType t) => switch (t) {
      TxnType.saleInvoice || TxnType.paymentIn || TxnType.otherIncome => AppColors.positive,
      TxnType.purchaseBill || TxnType.paymentOut || TxnType.expense => AppColors.negative,
      TxnType.saleReturn || TxnType.purchaseReturn => AppColors.warning,
      TxnType.estimate => AppColors.violet,
      TxnType.deliveryChallan => AppColors.sky,
      TxnType.purchaseOrder => AppColors.accent,
      TxnType.transfer => AppColors.brand,
    };
