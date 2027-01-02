import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';

void main() {
  group('SiteGpsHelper & ConsumerRecord GPS Location Tests', () {
    test('1. Coordinate validation rejects zero/out-of-range/low-accuracy live GPS and accepts accurate pins', () {
      expect(
        SiteGpsHelper.validateCoordinates(latitude: 0.0, longitude: 0.0, accuracyMeters: 5.0),
        isNotNull,
      );
      expect(
        SiteGpsHelper.validateCoordinates(latitude: 95.0, longitude: 74.0, isManual: true),
        isNotNull,
      );
      expect(
        SiteGpsHelper.validateCoordinates(latitude: 21.14, longitude: 185.0, isManual: true),
        isNotNull,
      );
      expect(
        SiteGpsHelper.validateCoordinates(
          latitude: 21.1458,
          longitude: 74.7891,
          accuracyMeters: 240.0,
          isManual: false,
        ),
        contains('GPS accuracy is low'),
      );
      expect(
        SiteGpsHelper.validateCoordinates(
          latitude: 21.1458,
          longitude: 74.7891,
          accuracyMeters: 12.0,
          isManual: false,
        ),
        isNull,
      );
    });

    test('2. Manual input parser extracts coordinates from plain pairs and Google Maps URLs', () {
      final p1 = SiteGpsHelper.parseCoordinatesInput('21.145800, 74.789100');
      expect(p1, isNotNull);
      expect(p1!.latitude, closeTo(21.1458, 0.0001));
      expect(p1.longitude, closeTo(74.7891, 0.0001));

      final p2 = SiteGpsHelper.parseCoordinatesInput(
        'https://www.google.com/maps/search/?api=1&query=21.145800,74.789100',
      );
      expect(p2, isNotNull);
      expect(p2!.latitude, closeTo(21.1458, 0.0001));

      final p3 = SiteGpsHelper.parseCoordinatesInput(
        'https://www.google.com/maps/place/Test/@21.1458,74.7891,17z/data=!3m1!4b1!4m5!3m4!1s0x0:0x0!8m2!3d21.145812!4d74.789134',
      );
      expect(p3, isNotNull);
      expect(p3!.latitude, closeTo(21.145812, 0.00001));
      expect(p3.longitude, closeTo(74.789134, 0.00001));
    });

    test('3. Share message includes Customer Name, Mobile Number, Village/Address & Google Maps Links', () {
      final msg = SiteGpsHelper.buildShareLocationMessage(
        customerName: 'Ramesh Patil',
        consumerNo: '096580018570',
        mobile: '9876543210',
        village: 'Nardana',
        address: 'Plot 12, Near Temple, Nardana',
        latitude: 21.1458,
        longitude: 74.7891,
      );

      expect(msg, contains('Customer Name: Ramesh Patil'));
      expect(msg, contains('Mobile Number: 9876543210'));
      expect(msg, contains('Village / Address: Nardana (Plot 12, Near Temple, Nardana)'));
      expect(
        msg,
        contains('https://www.google.com/maps/search/?api=1&query=21.145800,74.789100'),
      );
      expect(
        msg,
        contains('https://www.google.com/maps/dir/?api=1&destination=21.145800,74.789100'),
      );
    });

    test('4. ConsumerRecord serializes & deserializes site GPS fields cleanly', () {
      final r = ConsumerRecord.fromJson({
        'id': 'cust-gps-1',
        'consumer_no': '097030010799',
        'name': 'Shankarrao Pawar',
        'mobile': '9823001122',
        'address': 'At Post Betawad',
        'village_city': 'Betawad',
        'site_latitude': 21.234567,
        'site_longitude': 74.876543,
        'site_gps_accuracy_meters': 9.2,
        'site_gps_source': 'gps',
      });

      expect(r.hasSiteGps, isTrue);
      expect(r.displayVillage, 'Betawad');
      expect(
        r.googleMapsViewUrl,
        'https://www.google.com/maps/search/?api=1&query=21.234567,74.876543',
      );
      final json = r.toJson();
      expect(json['site_latitude'], 21.234567);
      expect(json['site_longitude'], 74.876543);
      expect(json['site_gps_source'], 'gps');
    });
  });
}
