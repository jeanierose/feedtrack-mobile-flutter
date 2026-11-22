class DashboardSummary {
  final double feedProduced;
  final int productionBatches;
  final int pendingOrders;
  final int completedOrders;
  final int transactions;
  final double totalRevenue;

  const DashboardSummary({
    required this.feedProduced,
    required this.productionBatches,
    required this.pendingOrders,
    required this.completedOrders,
    required this.transactions,
    required this.totalRevenue,
  });

  factory DashboardSummary.fromJson(Map<String, dynamic> json) {
    return DashboardSummary(
      feedProduced: _readDouble(json['feed_produced']),
      productionBatches: _readInt(json['production_batches']),
      pendingOrders: _readInt(json['pending_orders']),
      completedOrders: _readInt(json['completed_orders']),
      transactions: _readInt(json['transactions']),
      totalRevenue: _readDouble(json['total_revenue']),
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
