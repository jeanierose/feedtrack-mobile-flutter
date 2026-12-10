import 'dart:async';

import 'package:feedtrack_fluttermobile/models/customer_service_request.dart';
import 'package:feedtrack_fluttermobile/providers/service_request_provider.dart';
import 'package:feedtrack_fluttermobile/services/service_request_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _Service extends ServiceRequestService {
  final saved = Completer<CustomerServiceRequest>();
  int submissions = 0;

  @override
  Future<CustomerServiceRequest> submit(Map<String, Object?> data) {
    submissions++;
    return saved.future;
  }

  @override
  Future<List<CustomerServiceRequest>> history() async => [await saved.future];
}

void main() {
  test(
    'service history refreshes from the API after a confirmed request',
    () async {
      final service = _Service();
      final provider = ServiceRequestProvider(service: service);
      addTearDown(provider.dispose);
      final pending = provider.submit(const {'service_type': 'copra_milling'});
      await expectLater(provider.submit(const {}), throwsStateError);
      expect(service.submissions, 1);
      expect(provider.requests, isEmpty);

      final saved = CustomerServiceRequest.fromJson(const {
        'id': 7,
        'request_number': 'REQ-0007',
        'service_label': 'Copra milling',
        'quantity': '5.00',
        'unit': 'kg',
        'status': 'pending',
        'created_at': '2026-11-25T01:00:00Z',
      });
      service.saved.complete(saved);
      expect(await pending, same(saved));
      expect(provider.requests, [saved]);
      expect(saved.requestNumber, 'REQ-0007');
    },
  );
}
