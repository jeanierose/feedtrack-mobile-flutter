enum CustomerServiceType {
  customFeedFormulation('custom_feed_formulation', 'Custom feed formulation'),
  cornCrackingMilling('corn_cracking_milling', 'Corn cracking/milling'),
  copraMilling('copra_milling', 'Copra milling');

  const CustomerServiceType(this.value, this.label);

  final String value;
  final String label;
}

class CustomerServiceRequest {
  const CustomerServiceRequest({
    required this.id,
    required this.requestNumber,
    required this.serviceLabel,
    required this.quantity,
    required this.unit,
    required this.status,
    required this.createdAt,
    this.instructions,
  });

  final int id;
  final String requestNumber;
  final String serviceLabel;
  final String quantity;
  final String unit;
  final String status;
  final DateTime createdAt;
  final String? instructions;

  factory CustomerServiceRequest.fromJson(Map<String, dynamic> json) {
    String requiredText(String key) {
      final value = json[key]?.toString();
      if (value == null || value.trim().isEmpty) {
        throw FormatException('Service request response is missing $key.');
      }
      return value;
    }

    return CustomerServiceRequest(
      id: int.parse(requiredText('id')),
      requestNumber: requiredText('request_number'),
      serviceLabel: requiredText('service_label'),
      quantity: requiredText('quantity'),
      unit: requiredText('unit'),
      status: requiredText('status'),
      createdAt: DateTime.parse(requiredText('created_at')),
      instructions: json['instructions'] as String?,
    );
  }
}
