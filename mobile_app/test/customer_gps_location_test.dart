import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:mobile_app/services/site_gps_capture_service.dart';
import 'package:mobile_app/widgets/customer_gps_location_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final baseCustomer = ConsumerRecord(
    id: 'cust-1',
    consumerNo: '097030010799',
    name: 'Shankarrao Pawar',
    mobile: '9876543210',
    villageCity: 'Betawad',
    address: 'Main Road, Betawad, Dhule',
  );

  group('Mobile App — Customer Site GPS Location & Sharing Widget Tests', () {
    testWidgets('1. Captures live GPS, verifies accuracy sheet & saves to customer record',
        (tester) async {
      ConsumerRecord current = baseCustomer;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (ctx, setState) => SingleChildScrollView(
                child: CustomerGpsLocationCard(
                  record: current,
                  canEdit: true,
                  captureOverrideForTesting: () async => SiteGpsCaptureResult(
                    latitude: 21.234567,
                    longitude: 74.876543,
                    accuracyMeters: 8.5,
                    capturedAt: DateTime(2027, 1, 2, 12, 10),
                  ),
                  saveOverrideForTesting: ({
                    required double latitude,
                    required double longitude,
                    double? accuracyMeters,
                    required String source,
                  }) async =>
                      current.copyWith(
                        siteLatitude: latitude,
                        siteLongitude: longitude,
                        siteGpsAccuracyMeters: accuracyMeters,
                        siteGpsSource: source,
                      ),
                  onRecordUpdated: (updated) => setState(() => current = updated),
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Capture GPS Location'), findsOneWidget);
      expect(find.text('Manual'), findsOneWidget);
      expect(find.text('Shankarrao Pawar'), findsOneWidget);
      expect(find.text('Betawad'), findsOneWidget);

      await tester.tap(find.text('Capture GPS Location'));
      await tester.pumpAndSettle();

      expect(find.text('Verify Captured Site GPS'), findsOneWidget);
      expect(find.text('Latitude: 21.234567'), findsOneWidget);
      expect(find.text('Longitude: 74.876543'), findsOneWidget);

      await tester.tap(find.text('Save Site Location'));
      await tester.pumpAndSettle();

      expect(find.text('Update GPS Location'), findsOneWidget);
      expect(find.text('View on Map'), findsOneWidget);
      expect(find.text('Navigate'), findsOneWidget);
      expect(find.text('Share Location'), findsOneWidget);
    });

    testWidgets('2. Share Location outputs Customer Name, Mobile, Village/Address & Google Maps link',
        (tester) async {
      String? sharedText;
      final withGps = baseCustomer.copyWith(
        siteLatitude: 21.234567,
        siteLongitude: 74.876543,
        siteGpsAccuracyMeters: 10.0,
        siteGpsSource: 'gps',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CustomerGpsLocationCard(
                record: withGps,
                canEdit: true,
                shareOverrideForTesting: (txt) async => sharedText = txt,
                onRecordUpdated: (_) {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('WhatsApp'), findsOneWidget);
      await tester.tap(find.text('Share Location'));
      await tester.pumpAndSettle();

      expect(sharedText, isNotNull);
      expect(sharedText, contains('Shankarrao Pawar'));
      expect(sharedText, contains('9876543210'));
      expect(sharedText, contains('Betawad'));
      expect(
        sharedText,
        contains('https://www.google.com/maps/search/?api=1&query=21.234567,74.876543'),
      );
    });
  });
}
