import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:admin_panel/widgets/customer_gps_location_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final customerWithGps = ConsumerRecord(
    id: 'cust-web-1',
    consumerNo: '096580018570',
    name: 'Vishwas Patil',
    mobile: '9876543210',
    villageCity: 'Nardana',
    address: 'Plot 5, Nardana',
    siteLatitude: 21.145800,
    siteLongitude: 74.789100,
    siteGpsAccuracyMeters: 12.0,
    siteGpsSource: 'gps',
  );

  group('Admin Web Panel — Customer Site GPS Location Card Tests', () {
    testWidgets('1. Displays Customer Location Details, Google Maps link, Navigate & WhatsApp Share',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WebCustomerGpsLocationCard(
              record: customerWithGps,
              canEdit: true,
              onRecordUpdated: (_) {},
            ),
          ),
        ),
      );

      expect(find.text('Customer Site GPS Location & Sharing'), findsOneWidget);
      expect(find.text('Customer: Vishwas Patil'), findsOneWidget);
      expect(find.text('Mobile: 9876543210'), findsOneWidget);
      expect(find.text('Village: Nardana'), findsOneWidget);
      expect(find.text('Latitude: 21.145800'), findsOneWidget);
      expect(find.text('Longitude: 74.789100'), findsOneWidget);
      expect(find.text('Open Google Maps'), findsOneWidget);
      expect(find.text('Navigate'), findsOneWidget);
      expect(find.text('Share via WhatsApp'), findsOneWidget);
      expect(find.text('Update Coordinates'), findsOneWidget);
    });

    testWidgets('2. Read-only Viewer role hides Update Coordinates while keeping Map & Share actions',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WebCustomerGpsLocationCard(
              record: customerWithGps,
              canEdit: false,
              onRecordUpdated: (_) {},
            ),
          ),
        ),
      );

      expect(find.text('Update Coordinates'), findsNothing);
      expect(find.text('Open Google Maps'), findsOneWidget);
      expect(find.text('Navigate'), findsOneWidget);
      expect(find.text('Share via WhatsApp'), findsOneWidget);
    });
  });
}
