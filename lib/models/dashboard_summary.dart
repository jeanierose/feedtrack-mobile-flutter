import 'production_batch.dart';

class DashboardSummary {
  final double feedProduced;
  final int productionBatches;
  final int pendingOrders;
  final int completedOrders;
  final int transactions;
  final double totalRevenue;
  final List<ProductionMaterialUsage>? rawMaterialUsage;
  final int missingMaterialSnapshots;
  final double? todayRevenue;
  final String? businessDate;
  final String? periodStart;
  final String? periodEnd;
  final int? todayTransactions;
  final int? awaitingDelivery;
  final int? completedDeliveries;
  final List<DashboardMetric> dailySales;
  final List<DashboardMetric> salesCategories;
  final List<DashboardMetric> bestSellingProducts;
  final List<DashboardMetric> salesUnits;
  final List<DashboardMetric> dailyProduction;
  final List<DashboardMetric> productionCategories;
  final ProductionDaySummary? productionToday;

  const DashboardSummary({
    required this.feedProduced,
    required this.productionBatches,
    required this.pendingOrders,
    required this.completedOrders,
    required this.transactions,
    required this.totalRevenue,
    this.rawMaterialUsage,
    this.missingMaterialSnapshots = 0,
    this.todayRevenue,
    this.businessDate,
    this.periodStart,
    this.periodEnd,
    this.todayTransactions,
    this.awaitingDelivery,
    this.completedDeliveries,
    this.dailySales = const [],
    this.salesCategories = const [],
    this.bestSellingProducts = const [],
    this.salesUnits = const [],
    this.dailyProduction = const [],
    this.productionCategories = const [],
    this.productionToday,
  });

  factory DashboardSummary.fromJson(Map<String, dynamic> json) {
    final period = json['report_period'] as Map<String, dynamic>?;
    return DashboardSummary(
      feedProduced: _readDouble(json['feed_produced']),
      productionBatches: _readInt(json['production_batches']),
      pendingOrders: _readInt(json['pending_orders']),
      completedOrders: _readInt(json['completed_orders']),
      transactions: _readInt(json['transactions']),
      totalRevenue: _readDouble(json['total_revenue']),
      rawMaterialUsage: (json['raw_material_usage'] as List?)
          ?.cast<Map<String, dynamic>>()
          .map(ProductionMaterialUsage.summaryFromJson)
          .toList(growable: false),
      missingMaterialSnapshots: _readInt(json['missing_material_snapshots']),
      todayRevenue: double.tryParse(json['today_revenue'].toString()),
      businessDate: json['business_date'] as String?,
      periodStart: (period?['start_date'] ?? json['period_start']) as String?,
      periodEnd: (period?['end_date'] ?? json['period_end']) as String?,
      todayTransactions: int.tryParse(json['today_transactions'].toString()),
      awaitingDelivery: int.tryParse(json['awaiting_delivery'].toString()),
      completedDeliveries: int.tryParse(
        json['completed_deliveries'].toString(),
      ),
      dailySales: DashboardMetric.read(json['daily_sales']),
      salesCategories: DashboardMetric.read(json['sales_categories']),
      bestSellingProducts: DashboardMetric.read(json['best_selling_products']),
      salesUnits: DashboardMetric.read(json['sales_units']),
      dailyProduction: DashboardMetric.read(json['daily_production']),
      productionCategories: DashboardMetric.read(json['production_categories']),
      productionToday: json['today'] == null
          ? null
          : ProductionDaySummary.fromJson(
              json['today'] as Map<String, dynamic>,
            ),
    );
  }

  static int _readInt(Object? value) {
    if (value is int) {
      return value;
    }

    if (value is num) {
      return value.toInt();
    }

    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  static double _readDouble(Object? value) {
    if (value is num) {
      return value.toDouble();
    }

    return double.tryParse(value?.toString() ?? '') ?? 0;
  }
}

class ProductionDaySummary {
  const ProductionDaySummary({
    required this.date,
    required this.kilograms,
    required this.batches,
    required this.materialUsage,
    required this.missingSnapshots,
  });

  factory ProductionDaySummary.fromJson(Map<String, dynamic> json) {
    final date = json['date'];
    final kilograms = double.tryParse(json['feed_produced'].toString());
    final batches = int.tryParse(json['production_batches'].toString());
    final missing = int.tryParse(json['missing_material_snapshots'].toString());
    if (date is! String ||
        DateTime.tryParse(date) == null ||
        kilograms == null ||
        !kilograms.isFinite ||
        kilograms < 0 ||
        batches == null ||
        batches < 0 ||
        missing == null ||
        missing < 0 ||
        missing > batches) {
      throw const FormatException('Invalid daily production totals.');
    }
    return ProductionDaySummary(
      date: date,
      kilograms: kilograms,
      batches: batches,
      materialUsage: (json['raw_material_usage'] as List)
          .cast<Map<String, dynamic>>()
          .map(ProductionMaterialUsage.summaryFromJson)
          .toList(growable: false),
      missingSnapshots: missing,
    );
  }

  final String date;
  final double kilograms;
  final int batches;
  final List<ProductionMaterialUsage> materialUsage;
  final int missingSnapshots;
}

class DashboardMetric {
  const DashboardMetric(this.label, this.value);
  final String label;
  final double value;

  static List<DashboardMetric> read(Object? rows) => [
    if (rows is List)
      for (final row in rows.whereType<Map>())
        if (row['label'] case final String label)
          if (double.tryParse(row['value'].toString()) case final double value
              when value.isFinite)
            DashboardMetric(label, value),
  ];
}
