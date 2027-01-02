/// Pure helper utilities for Customer Site GPS coordinate validation,
/// manual coordinate/URL parsing, Google Maps links, and WhatsApp/Share messages.
class SiteGpsHelper {
  SiteGpsHelper._();

  /// Maximum allowed horizontal GPS inaccuracy in meters for live GPS capture.
  static const double maxAcceptableAccuracyMeters = 150.0;

  /// Threshold in meters for high-accuracy badge.
  static const double highAccuracyThresholdMeters = 25.0;

  static String formatCoordinate(double value) => value.toStringAsFixed(6);

  static String formatCoordinates(double lat, double lng) =>
      '${formatCoordinate(lat)}, ${formatCoordinate(lng)}';

  /// Opens exact pinned customer location in Google Maps.
  static String buildGoogleMapsViewUrl(double lat, double lng) {
    final fLat = formatCoordinate(lat);
    final fLng = formatCoordinate(lng);
    return 'https://www.google.com/maps/search/?api=1&query=$fLat,$fLng';
  }

  /// Opens turn-by-turn navigation in Google Maps for repair/installation teams.
  static String buildGoogleMapsNavigateUrl(double lat, double lng) {
    final fLat = formatCoordinate(lat);
    final fLng = formatCoordinate(lng);
    return 'https://www.google.com/maps/dir/?api=1&destination=$fLat,$fLng';
  }

  /// Validates latitude, longitude, and live GPS accuracy before saving.
  /// Returns `null` if valid, or a user-friendly error message otherwise.
  static String? validateCoordinates({
    required double? latitude,
    required double? longitude,
    double? accuracyMeters,
    bool isManual = false,
  }) {
    if (latitude == null || longitude == null || latitude.isNaN || longitude.isNaN) {
      return 'Valid Latitude and Longitude are required.';
    }
    if (latitude < -90 || latitude > 90) {
      return 'Latitude must be between -90 and 90.';
    }
    if (longitude < -180 || longitude > 180) {
      return 'Longitude must be between -180 and 180.';
    }
    if (latitude == 0.0 && longitude == 0.0) {
      return 'Invalid (0, 0) coordinates. Please capture actual site GPS location.';
    }
    if (!isManual && accuracyMeters != null) {
      if (accuracyMeters.isNaN || accuracyMeters <= 0) {
        return 'GPS accuracy reading is unavailable. Please retry outside.';
      }
      if (accuracyMeters > maxAcceptableAccuracyMeters) {
        return 'GPS accuracy is low (±${accuracyMeters.round()} m). Move to an open area and capture again, or use Manual Location Selection.';
      }
    }
    return null;
  }

  static String accuracyQualityLabel(double? accuracyMeters, {String? source}) {
    if ((source ?? '').toLowerCase() == 'manual') return 'Manual Location';
    if (accuracyMeters == null) return 'GPS Verified';
    if (accuracyMeters <= 15) return 'High Accuracy (±${accuracyMeters.toStringAsFixed(0)} m)';
    if (accuracyMeters <= 50) return 'Good Accuracy (±${accuracyMeters.toStringAsFixed(0)} m)';
    if (accuracyMeters <= maxAcceptableAccuracyMeters) {
      return 'Fair Accuracy (±${accuracyMeters.toStringAsFixed(0)} m)';
    }
    return 'Low Accuracy (±${accuracyMeters.toStringAsFixed(0)} m)';
  }

  /// Parses raw coordinates (`19.997453, 73.789802`) or Google Maps URLs
  /// (`?q=19.99,73.78`, `?query=19.99,73.78`, `@19.99,73.78`, `!3d19.99!4d73.78`).
  static ({double latitude, double longitude})? parseCoordinatesInput(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;

    // Pattern 1: !3d<lat>!4d<lng> inside Google Maps place URLs
    final pbMatch = RegExp(r'!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)').firstMatch(text);
    if (pbMatch != null) {
      final lat = double.tryParse(pbMatch.group(1)!);
      final lng = double.tryParse(pbMatch.group(2)!);
      if (lat != null && lng != null && validateCoordinates(latitude: lat, longitude: lng, isManual: true) == null) {
        return (latitude: lat, longitude: lng);
      }
    }

    // Pattern 2: @lat,lng or query=lat,lng or q=lat,lng or destination=lat,lng or ll=lat,lng or plain "lat, lng"
    final pairMatch = RegExp(
      r'(-?\d{1,2}(?:\.\d+)?)\s*[,;\s]\s*(-?\d{1,3}(?:\.\d+)?)',
    ).firstMatch(text);
    if (pairMatch != null) {
      final lat = double.tryParse(pairMatch.group(1)!);
      final lng = double.tryParse(pairMatch.group(2)!);
      if (lat != null && lng != null && validateCoordinates(latitude: lat, longitude: lng, isManual: true) == null) {
        return (latitude: lat, longitude: lng);
      }
    }
    return null;
  }

  /// Resolves the best display village/city string for sharing & details.
  static String resolveVillage({String? villageCity, String? address}) {
    final vc = villageCity?.trim() ?? '';
    if (vc.isNotEmpty) return vc;
    final addr = address?.trim() ?? '';
    if (addr.isNotEmpty) return addr;
    return '-';
  }

  /// Formats the WhatsApp / Share message including:
  /// Customer Name, Mobile Number, Village / Address, and Google Maps GPS Link.
  static String buildShareLocationMessage({
    required String customerName,
    String? mobile,
    String? village,
    String? address,
    required double latitude,
    required double longitude,
    String? consumerNo,
  }) {
    final cleanName = customerName.trim().isNotEmpty ? customerName.trim() : 'Customer';
    final cleanMobile = (mobile != null && mobile.trim().isNotEmpty) ? mobile.trim() : 'N/A';
    final cleanVillage = (village != null && village.trim().isNotEmpty) ? village.trim() : '';
    final cleanAddress = (address != null && address.trim().isNotEmpty) ? address.trim() : '';

    final String locationLine;
    if (cleanVillage.isNotEmpty &&
        cleanAddress.isNotEmpty &&
        cleanVillage.toLowerCase() != cleanAddress.toLowerCase()) {
      locationLine = '$cleanVillage ($cleanAddress)';
    } else if (cleanVillage.isNotEmpty) {
      locationLine = cleanVillage;
    } else if (cleanAddress.isNotEmpty) {
      locationLine = cleanAddress;
    } else {
      locationLine = 'N/A';
    }

    final mapUrl = buildGoogleMapsViewUrl(latitude, longitude);
    final navUrl = buildGoogleMapsNavigateUrl(latitude, longitude);
    final coords = formatCoordinates(latitude, longitude);
    final cnoLine = (consumerNo != null && consumerNo.trim().isNotEmpty)
        ? '\nConsumer No: ${consumerNo.trim()}'
        : '';

    return 'SIYA ONE — Customer Site Location\n'
        'Customer Name: $cleanName$cnoLine\n'
        'Mobile Number: $cleanMobile\n'
        'Village / Address: $locationLine\n'
        'GPS Coordinates: $coords\n'
        'Google Maps Link: $mapUrl\n'
        'Navigate: $navUrl';
  }

  /// Normalizes a phone number for `tel:` dialer links.
  /// Returns `null` if no usable digits remain.
  static String? normalizePhoneForDialer(String? mobile) {
    final raw = (mobile ?? '').trim();
    if (raw.isEmpty) return null;
    final hasPlus = raw.startsWith('+');
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 7) return null;
    return hasPlus ? '+$digits' : digits;
  }

  /// Builds a `tel:` URI string for direct dialer launch.
  static String? buildPhoneDialUrl(String? mobile) {
    final normalized = normalizePhoneForDialer(mobile);
    if (normalized == null) return null;
    return 'tel:$normalized';
  }
}
