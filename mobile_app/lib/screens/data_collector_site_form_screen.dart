import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/site_gps_capture_service.dart';
import '../services/supabase_service.dart';
import 'pm_barcode_scanner_screen.dart';

Uint8List? _toJpegBytes(Uint8List rawBytes) {
  if (PmInverterEngine.isValidJpegBytes(rawBytes)) return rawBytes;
  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) return null;
  return Uint8List.fromList(img.encodeJpg(decoded, quality: 88));
}

/// Combined single customer site form containing:
///   1. Customer Details (with direct Call button & Consumer No duplicate check)
///   2. GPS Details (Live Capture, Lat/Lng, Google Maps Link, Share, Update)
///   3. Inverter Details (Manufacturer + Add Company, kW Capacity, Serial +
///      Barcode/QR Scanner, JPEG Photo Camera/Upload, Duplicate Serial check)
///
/// Tracks GPS Collection & Inverter Data separately so Data Collector can save
/// Customer + GPS immediately even when Inverter Details are still pending.
class DataCollectorSiteFormScreen extends StatefulWidget {
  final List<PmVillage> villages;
  final List<ConsumerRecord> knownRecords;
  final List<String> initialManufacturers;
  final ConsumerRecord? existingCustomer;
  final PmInverterRecord? existingInverterRecord;
  final String? preselectedVillageKey;
  final bool canEditGps;
  final bool canEditInverter;
  final bool isAdmin;

  const DataCollectorSiteFormScreen({
    super.key,
    required this.villages,
    this.knownRecords = const [],
    this.initialManufacturers = PmInverterManufacturer.defaultList,
    this.existingCustomer,
    this.existingInverterRecord,
    this.preselectedVillageKey,
    this.canEditGps = true,
    this.canEditInverter = true,
    this.isAdmin = false,
  });

  @override
  State<DataCollectorSiteFormScreen> createState() =>
      _DataCollectorSiteFormScreenState();
}

class _DataCollectorSiteFormScreenState
    extends State<DataCollectorSiteFormScreen> {
  static const Color _navy = Color(0xFF0F2D69);
  static const Color _emerald = Color(0xFF059669);
  static const Color _sky = Color(0xFF0284C7);
  static const Color _amber = Color(0xFFD97706);

  final _formKey = GlobalKey<FormState>();
  final ImagePicker _picker = ImagePicker();

  late TextEditingController _nameCtrl;
  late TextEditingController _mobileCtrl;
  late TextEditingController _consumerNoCtrl;
  late TextEditingController _addressCtrl;
  late TextEditingController _latCtrl;
  late TextEditingController _lngCtrl;
  late TextEditingController _capacityCtrl;
  late TextEditingController _serialCtrl;

  String? _selectedVillageId;
  late List<String> _manufacturers;
  String? _manufacturer;

  bool _capturingGps = false;
  double? _gpsAccuracy;
  String _gpsSource = 'manual';

  Uint8List? _newJpegBytes;
  String? _newJpegFileName;
  String? _existingSignedPhotoUrl;
  String? _duplicateCustomerError;
  String? _duplicateSerialError;
  String? _formError;
  bool _saving = false;

  DataCollectorRepository get _dcRepo =>
      DataCollectorRepository(SupabaseService.client);
  PmInverterRepository get _invRepo =>
      PmInverterRepository(SupabaseService.client);

  bool get _isExistingCustomer => widget.existingCustomer != null;
  bool get _isInverterLocked =>
      widget.existingInverterRecord != null && !widget.isAdmin;

  @override
  void initState() {
    super.initState();
    final cust = widget.existingCustomer;
    final inv = widget.existingInverterRecord;

    _nameCtrl = TextEditingController(text: cust?.name ?? '');
    _mobileCtrl = TextEditingController(text: cust?.mobile ?? '');
    _consumerNoCtrl = TextEditingController(text: cust?.consumerNo ?? '');
    _addressCtrl = TextEditingController(text: cust?.address ?? '');
    _latCtrl = TextEditingController(
      text: cust?.siteLatitude != null
          ? SiteGpsHelper.formatCoordinate(cust!.siteLatitude!)
          : '',
    );
    _lngCtrl = TextEditingController(
      text: cust?.siteLongitude != null
          ? SiteGpsHelper.formatCoordinate(cust!.siteLongitude!)
          : '',
    );
    _gpsAccuracy = cust?.siteGpsAccuracyMeters;
    _gpsSource = cust?.siteGpsSource ?? 'manual';

    final cap = (inv?.systemCapacity.trim().isNotEmpty == true)
        ? inv!.systemCapacity.trim()
        : (cust?.systemCapacity?.trim() ?? '');
    _capacityCtrl = TextEditingController(text: cap);
    _serialCtrl = TextEditingController(text: inv?.serialNumber ?? '');

    _manufacturers = PmInverterManufacturer.mergeOptions(
      widget.initialManufacturers,
      inv?.manufacturerName,
    );
    _manufacturer = (inv != null && inv.manufacturerName.trim().isNotEmpty)
        ? _manufacturers.firstWhere(
            (m) =>
                m.toLowerCase().trim() ==
                inv.manufacturerName.toLowerCase().trim(),
            orElse: () => inv.manufacturerName,
          )
        : null;

    if (widget.villages.isNotEmpty) {
      _selectedVillageId = widget.villages.first.id;
      final matchKey = cust != null
          ? DataCollectorEngine.recordVillageKey(cust)
          : widget.preselectedVillageKey;
      if (matchKey != null && matchKey.isNotEmpty) {
        for (final v in widget.villages) {
          if (DataCollectorEngine.normalizeVillageKey(v.name) == matchKey) {
            _selectedVillageId = v.id;
            break;
          }
        }
      }
    }

    if (inv != null) {
      _loadExistingInverterPhoto(inv);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _mobileCtrl.dispose();
    _consumerNoCtrl.dispose();
    _addressCtrl.dispose();
    _latCtrl.dispose();
    _lngCtrl.dispose();
    _capacityCtrl.dispose();
    _serialCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadExistingInverterPhoto(PmInverterRecord inv) async {
    try {
      final url = await _invRepo.resolvePhotoSignedUrl(inv);
      if (mounted && url != null && url.isNotEmpty) {
        setState(() => _existingSignedPhotoUrl = url);
      }
    } catch (_) {}
  }

  ({double? lat, double? lng}) get _parsedCoords {
    final lat = double.tryParse(_latCtrl.text.trim());
    final lng = double.tryParse(_lngCtrl.text.trim());
    if (lat == null ||
        lng == null ||
        SiteGpsHelper.validateCoordinates(
              latitude: lat,
              longitude: lng,
              isManual: true,
            ) !=
            null) {
      return (lat: null, lng: null);
    }
    return (lat: lat, lng: lng);
  }

  bool get _hasValidGps => _parsedCoords.lat != null && _parsedCoords.lng != null;

  bool get _hasInverterCompleted =>
      widget.existingInverterRecord != null ||
      (_manufacturer != null &&
          _serialCtrl.text.trim().isNotEmpty &&
          (_newJpegBytes != null ||
              (widget.existingInverterRecord?.photoStoragePath.isNotEmpty ??
                  false)));

  bool get _hasAnyInverterInput =>
      _manufacturer != null ||
      _serialCtrl.text.trim().isNotEmpty ||
      _newJpegBytes != null ||
      widget.existingInverterRecord != null;

  String get _selectedVillageName {
    for (final v in widget.villages) {
      if (v.id == _selectedVillageId) return v.name;
    }
    return widget.existingCustomer?.displayVillage ?? '-';
  }

  Future<void> _openUrl(String url, String err) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _captureLiveGps() async {
    if (_capturingGps || _saving) return;
    setState(() {
      _capturingGps = true;
      _formError = null;
    });
    try {
      final res = await SiteGpsCaptureService.captureLiveGps();
      if (!mounted) return;
      setState(() {
        _latCtrl.text = SiteGpsHelper.formatCoordinate(res.latitude);
        _lngCtrl.text = SiteGpsHelper.formatCoordinate(res.longitude);
        _gpsAccuracy = res.accuracyMeters;
        _gpsSource = 'gps';
        _capturingGps = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'GPS captured (${SiteGpsHelper.accuracyQualityLabel(res.accuracyMeters, source: 'gps')}).',
          ),
          backgroundColor: _emerald,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _capturingGps = false;
        _formError = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  Future<void> _pasteCoordinatesDialog() async {
    final pasteCtrl = TextEditingController();
    final coords = await showDialog<({double latitude, double longitude})>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste Coordinates / Map Link'),
        content: TextField(
          controller: pasteCtrl,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Google Maps URL or "Lat, Lng"',
            hintText: 'https://maps.google.com/?q=21.123456,74.654321',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final parsed = SiteGpsHelper.parseCoordinatesInput(pasteCtrl.text);
              if (parsed == null) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(
                    content: Text('Could not read valid Latitude & Longitude.'),
                    backgroundColor: Colors.red,
                  ),
                );
                return;
              }
              Navigator.pop(ctx, parsed);
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    pasteCtrl.dispose();
    if (coords != null && mounted) {
      setState(() {
        _latCtrl.text = SiteGpsHelper.formatCoordinate(coords.latitude);
        _lngCtrl.text = SiteGpsHelper.formatCoordinate(coords.longitude);
        _gpsSource = 'manual';
        _gpsAccuracy = null;
      });
    }
  }

  Future<void> _shareLocation() async {
    final coords = _parsedCoords;
    if (coords.lat == null || coords.lng == null) return;
    final msg = SiteGpsHelper.buildShareLocationMessage(
      customerName: _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : 'Customer',
      consumerNo: _consumerNoCtrl.text.trim(),
      mobile: _mobileCtrl.text.trim(),
      village: _selectedVillageName,
      address: _addressCtrl.text.trim(),
      latitude: coords.lat!,
      longitude: coords.lng!,
    );
    await SharePlus.instance.share(
      ShareParams(
        text: msg,
        subject: 'SIYA ONE Site Location - ${_nameCtrl.text.trim()}',
      ),
    );
  }

  Future<void> _addCompanyDialog() async {
    final ctrl = TextEditingController();
    final added = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Inverter Manufacturer'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Manufacturer Company Name *',
            hintText: 'e.g. Growatt, Luminous, Deye',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (ctrl.text.trim().length >= 2) {
                Navigator.pop(ctx, ctrl.text.trim());
              }
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (added == null || added.isEmpty) return;

    String resolved = added;
    try {
      resolved = await _invRepo.addManufacturer(resolved);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _manufacturers = PmInverterManufacturer.mergeOptions(_manufacturers, resolved);
      _manufacturer = resolved;
    });
  }

  Future<void> _scanBarcodeOrQr() async {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const PmBarcodeScannerScreen()),
    );
    if (scanned == null || scanned.trim().isEmpty) return;
    setState(() {
      _serialCtrl.text = scanned.trim();
      _duplicateSerialError = null;
    });
    await _checkSerialDuplicate();
  }

  Future<void> _captureOrPickJpeg(ImageSource source) async {
    try {
      final XFile? file = await _picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (file == null) return;
      final rawBytes = await file.readAsBytes();
      final jpegBytes = _toJpegBytes(rawBytes);
      if (jpegBytes == null || !PmInverterEngine.isValidJpegBytes(jpegBytes)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Invalid photo format. Please capture/select a JPEG photo.'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }
      if (jpegBytes.length > PmInverterEngine.maxPhotoBytes) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Photo exceeds 10 MB limit. Please pick a smaller image.'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }
      if (!mounted) return;
      setState(() {
        _newJpegBytes = jpegBytes;
        _newJpegFileName = file.name;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not read photo: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _checkSerialDuplicate() async {
    final serial = _serialCtrl.text.trim();
    if (serial.isEmpty) {
      setState(() => _duplicateSerialError = null);
      return;
    }
    try {
      final res = await _invRepo.checkDuplicateSerial(
        serial,
        excludeCustomerId: widget.existingCustomer?.id,
        isAdminFallback: widget.isAdmin,
      );
      if (!mounted) return;
      setState(() {
        _duplicateSerialError = res.exists
            ? res.buildDuplicateMessage(isAdmin: widget.isAdmin)
            : null;
      });
    } catch (_) {}
  }

  Future<void> _submitCombined() async {
    if (_saving) return;
    setState(() {
      _formError = null;
      _duplicateCustomerError = null;
      _duplicateSerialError = null;
    });
    if (!_formKey.currentState!.validate()) return;

    if (!_isExistingCustomer &&
        (_selectedVillageId == null || _selectedVillageId!.isEmpty)) {
      setState(() => _formError = 'Please select an assigned Village.');
      return;
    }

    // 1. Duplicate Consumer Number check locally first (only for new customers)
    if (!_isExistingCustomer) {
      final localDup = DataCollectorEngine.findDuplicateByConsumerNo(
        widget.knownRecords,
        _consumerNoCtrl.text.trim(),
      );
      if (localDup != null) {
        setState(() {
          _duplicateCustomerError =
              'Duplicate blocked: Consumer Number already belongs to ${localDup.name}.';
        });
        return;
      }
    }

    // 2. GPS Coordinates — Compulsory when Data Collector can edit GPS
    final latText = _latCtrl.text.trim();
    final lngText = _lngCtrl.text.trim();
    double? lat;
    double? lng;
    if (widget.canEditGps && (latText.isEmpty || lngText.isEmpty)) {
      setState(() {
        _formError =
            'Site GPS Location is compulsory. Please capture live GPS or enter valid coordinates.';
      });
      return;
    }
    if (latText.isNotEmpty || lngText.isNotEmpty) {
      lat = double.tryParse(latText);
      lng = double.tryParse(lngText);
      final gpsErr = SiteGpsHelper.validateCoordinates(
        latitude: lat,
        longitude: lng,
        accuracyMeters: _gpsSource == 'gps' ? _gpsAccuracy : null,
        isManual: _gpsSource != 'gps',
      );
      if (gpsErr != null) {
        setState(() => _formError = gpsErr);
        return;
      }
    }

    // 3. Validate Inverter Details only when unlocked & Collector started filling
    final saveInverter =
        widget.canEditInverter && !_isInverterLocked && _hasAnyInverterInput;
    if (saveInverter) {
      final invErr = PmInverterEngine.validateSubmission(
        customerId: widget.existingCustomer?.id ?? 'pending-new-customer',
        manufacturerName: _manufacturer,
        serialNumber: _serialCtrl.text.trim(),
        newPhotoBytes: _newJpegBytes,
        newPhotoFileName: _newJpegFileName,
        existingPhotoStoragePath: widget.existingInverterRecord?.photoStoragePath,
      );
      if (invErr != null) {
        setState(() => _formError = invErr);
        return;
      }
    }

    setState(() => _saving = true);
    try {
      // Remote duplicate consumer check for newly added customers only
      if (!_isExistingCustomer) {
        final remoteDup = await _dcRepo.checkDuplicateConsumerNo(
          _consumerNoCtrl.text.trim(),
        );
        if (remoteDup != null) {
          if (!mounted) return;
          setState(() {
            _saving = false;
            _duplicateCustomerError =
                'Duplicate blocked: Consumer Number already belongs to ${remoteDup.name}.';
          });
          return;
        }
      }

      if (saveInverter) {
        final dupSerial = await _invRepo.checkDuplicateSerial(
          _serialCtrl.text.trim(),
          excludeCustomerId: widget.existingCustomer?.id,
          isAdminFallback: widget.isAdmin,
        );
        if (dupSerial.exists) {
          if (!mounted) return;
          setState(() {
            _saving = false;
            _duplicateSerialError =
                dupSerial.buildDuplicateMessage(isAdmin: widget.isAdmin);
          });
          return;
        }
      }

      // 4. Save Customer + GPS first (even if Inverter is not filled yet!)
      final savedCustomer = await _dcRepo.upsertCollectedSite(
        name: _nameCtrl.text.trim(),
        mobile: _mobileCtrl.text.trim(),
        consumerNo: _consumerNoCtrl.text.trim(),
        villageId: _selectedVillageId!,
        address: _addressCtrl.text.trim(),
        latitude: widget.canEditGps ? lat : null,
        longitude: widget.canEditGps ? lng : null,
        accuracyMeters: widget.canEditGps ? _gpsAccuracy : null,
        gpsSource: _gpsSource,
        existingCustomerId: widget.existingCustomer?.id,
        systemCapacity: _capacityCtrl.text.trim(),
      );

      // 5. Save Inverter details against the saved customer record if provided
      if (saveInverter && savedCustomer.id != null) {
        final item = PmCompletedInstallationItem(
          customerId: savedCustomer.id!,
          consumerNo: savedCustomer.consumerNo,
          customerName: savedCustomer.name,
          mobile: savedCustomer.mobile ?? '',
          villageName: _selectedVillageName,
          address: savedCustomer.address ?? '',
          systemCapacity: _capacityCtrl.text.trim().isNotEmpty
              ? _capacityCtrl.text.trim()
              : (savedCustomer.systemCapacity ?? ''),
          inverterRecord: widget.existingInverterRecord,
        );
        await _invRepo.saveInverterRecord(
          customer: item,
          manufacturerName: _manufacturer!,
          serialNumber: _serialCtrl.text.trim(),
          isAdmin: widget.isAdmin,
          newJpegBytes: _newJpegBytes,
          newFileName: _newJpegFileName,
          overrideCapacityKw: _capacityCtrl.text.trim(),
        );
      }

      if (!mounted) return;
      Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saveInverter
                ? 'Saved Customer, GPS & Inverter Data for ${savedCustomer.name}.'
                : 'Saved Customer & GPS for ${savedCustomer.name} (Inverter pending).',
          ),
          backgroundColor: _emerald,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final dialUrl = SiteGpsHelper.buildPhoneDialUrl(_mobileCtrl.text);
    final coords = _parsedCoords;
    final mapUrl = (coords.lat != null && coords.lng != null)
        ? SiteGpsHelper.buildGoogleMapsViewUrl(coords.lat!, coords.lng!)
        : null;
    final navUrl = (coords.lat != null && coords.lng != null)
        ? SiteGpsHelper.buildGoogleMapsNavigateUrl(coords.lat!, coords.lng!)
        : null;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.existingCustomer == null
                  ? 'Collect Customer Site'
                  : 'Update Customer Site',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const Text(
              'SIYA ONE — Combined GPS & Inverter Form',
              style: TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ],
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 36),
          children: [
            // Separate Status Strip
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _statusChip(
                  label: _hasValidGps ? 'GPS Completed' : 'GPS Pending',
                  done: _hasValidGps,
                  icon: Icons.location_on_rounded,
                ),
                _statusChip(
                  label: _hasInverterCompleted
                      ? 'Inverter Completed'
                      : 'Inverter Pending',
                  done: _hasInverterCompleted,
                  icon: Icons.solar_power_rounded,
                ),
              ],
            ),
            const SizedBox(height: 12),

            if (_formError != null)
              _errorBox(_formError!),
            if (_duplicateCustomerError != null)
              _errorBox(_duplicateCustomerError!),
            if (_duplicateSerialError != null)
              _errorBox(_duplicateSerialError!),

            // SECTION 1: CUSTOMER DETAILS
            _sectionCard(
              title: _isExistingCustomer
                  ? '1. Customer Details (Locked — Read Only)'
                  : '1. Customer Details',
              icon: _isExistingCustomer ? Icons.lock_outline_rounded : Icons.person_pin_circle_rounded,
              accent: _navy,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_isExistingCustomer) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.blueGrey.shade200),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.lock_rounded, size: 16, color: Color(0xFF475569)),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Existing customer details cannot be modified. Collect GPS and Inverter data below.',
                              style: TextStyle(fontSize: 11.5, color: Color(0xFF334155), fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  DropdownButtonFormField<String>(
                    initialValue: _selectedVillageId,
                    decoration: InputDecoration(
                      labelText: 'Village *',
                      prefixIcon: const Icon(Icons.location_city_outlined),
                      border: const OutlineInputBorder(),
                      filled: _isExistingCustomer,
                      fillColor: _isExistingCustomer ? const Color(0xFFF8FAFC) : null,
                    ),
                    items: widget.villages
                        .map((v) => DropdownMenuItem(value: v.id, child: Text(v.name)))
                        .toList(),
                    onChanged: (_saving || _isExistingCustomer)
                        ? null
                        : (v) => setState(() => _selectedVillageId = v),
                    validator: (v) => _isExistingCustomer
                        ? null
                        : ((v == null || v.isEmpty) ? 'Village is required' : null),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _nameCtrl,
                    readOnly: _isExistingCustomer,
                    enabled: !_isExistingCustomer,
                    decoration: InputDecoration(
                      labelText: 'Customer Name *',
                      prefixIcon: const Icon(Icons.person_outline),
                      border: const OutlineInputBorder(),
                      filled: _isExistingCustomer,
                      fillColor: _isExistingCustomer ? const Color(0xFFF8FAFC) : null,
                    ),
                    validator: (v) => _isExistingCustomer
                        ? null
                        : ((v == null || v.trim().isEmpty) ? 'Required' : null),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _mobileCtrl,
                          readOnly: _isExistingCustomer,
                          enabled: !_isExistingCustomer,
                          keyboardType: TextInputType.phone,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: 'Mobile Number *',
                            prefixIcon: const Icon(Icons.phone_outlined),
                            border: const OutlineInputBorder(),
                            filled: _isExistingCustomer,
                            fillColor: _isExistingCustomer ? const Color(0xFFF8FAFC) : null,
                          ),
                          validator: (v) {
                            if (_isExistingCustomer) return null;
                            final d = (v ?? '').replaceAll(RegExp(r'[^0-9]'), '');
                            return d.length < 10 ? 'Enter 10-digit mobile' : null;
                          },
                        ),
                      ),
                      if (dialUrl != null) ...[
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 54,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: _emerald,
                            ),
                            onPressed: () =>
                                _openUrl(dialUrl, 'Unable to open phone dialer.'),
                            icon: const Icon(Icons.call, size: 18),
                            label: const Text('Call'),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _consumerNoCtrl,
                    readOnly: _isExistingCustomer,
                    enabled: !_isExistingCustomer,
                    decoration: InputDecoration(
                      labelText: 'Consumer Number *',
                      prefixIcon: const Icon(Icons.confirmation_number_outlined),
                      border: const OutlineInputBorder(),
                      filled: _isExistingCustomer,
                      fillColor: _isExistingCustomer ? const Color(0xFFF8FAFC) : null,
                    ),
                    validator: (v) => _isExistingCustomer
                        ? null
                        : (ConsumerNoNormalizer.normalize(v).isEmpty
                            ? 'Required'
                            : null),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _addressCtrl,
                    readOnly: _isExistingCustomer,
                    enabled: !_isExistingCustomer,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: 'Site Address',
                      prefixIcon: const Icon(Icons.home_work_outlined),
                      border: const OutlineInputBorder(),
                      filled: _isExistingCustomer,
                      fillColor: _isExistingCustomer ? const Color(0xFFF8FAFC) : null,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // SECTION 2: GPS DETAILS
            if (widget.canEditGps || _hasValidGps)
              _sectionCard(
                title: widget.canEditGps
                    ? '2. GPS Details * (Compulsory)'
                    : '2. GPS Details',
                icon: Icons.location_on_rounded,
                accent: _sky,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.canEditGps)
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: _sky),
                            onPressed: _capturingGps || _saving ? null : _captureLiveGps,
                            icon: _capturingGps
                                ? const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.my_location_rounded, size: 18),
                            label: Text(_capturingGps
                                ? 'Capturing GPS...'
                                : (_hasValidGps ? 'Update Live GPS' : 'Capture GPS Location')),
                          ),
                          OutlinedButton.icon(
                            onPressed: _saving ? null : _pasteCoordinatesDialog,
                            icon: const Icon(Icons.edit_location_alt, size: 17),
                            label: const Text('Paste Map Link / Coords'),
                          ),
                        ],
                      ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _latCtrl,
                            readOnly: !widget.canEditGps,
                            onChanged: (_) => setState(() => _gpsSource = 'manual'),
                            keyboardType: const TextInputType.numberWithOptions(
                              signed: true,
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Latitude',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextFormField(
                            controller: _lngCtrl,
                            readOnly: !widget.canEditGps,
                            onChanged: (_) => setState(() => _gpsSource = 'manual'),
                            keyboardType: const TextInputType.numberWithOptions(
                              signed: true,
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Longitude',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (mapUrl != null && navUrl != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFA7F3D0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            InkWell(
                              onTap: () => _openUrl(mapUrl, 'Unable to open Google Maps.'),
                              child: Text(
                                mapUrl,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF047857),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                                  onPressed: () => _openUrl(mapUrl, 'Unable to open Google Maps.'),
                                  icon: const Icon(Icons.map_rounded, size: 15),
                                  label: const Text('Open Maps'),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                                  onPressed: () => _openUrl(navUrl, 'Unable to open navigation.'),
                                  icon: const Icon(Icons.directions_rounded, size: 15),
                                  label: const Text('Navigate'),
                                ),
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: _emerald,
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  onPressed: _shareLocation,
                                  icon: const Icon(Icons.share_rounded, size: 15),
                                  label: const Text('Share Location'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 12),

            // SECTION 3: INVERTER DETAILS
            if (widget.canEditInverter || widget.existingInverterRecord != null)
              _sectionCard(
                title: _isInverterLocked
                    ? '3. Inverter Details (Uploaded & Locked)'
                    : '3. Inverter Details (Optional — fill when available)',
                icon: Icons.solar_power_rounded,
                accent: _emerald,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_isInverterLocked)
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFF6EE7B7)),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.lock_outline_rounded, size: 16, color: Color(0xFF065F46)),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Photo & Serial No already uploaded (Locked). Only Admin can delete an invalid serial number. You can still update GPS above.',
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF065F46)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _manufacturer,
                            decoration: const InputDecoration(
                              labelText: 'Manufacturer Name',
                              border: OutlineInputBorder(),
                            ),
                            items: _manufacturers
                                .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                                .toList(),
                            onChanged: (widget.canEditInverter && !_isInverterLocked && !_saving)
                                ? (v) => setState(() => _manufacturer = v)
                                : null,
                          ),
                        ),
                        if (widget.canEditInverter && !_isInverterLocked) ...[
                          const SizedBox(width: 8),
                          SizedBox(
                            height: 54,
                            child: OutlinedButton.icon(
                              onPressed: _saving ? null : _addCompanyDialog,
                              icon: const Icon(Icons.add_business_rounded, size: 18),
                              label: const Text('Add'),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _capacityCtrl,
                      readOnly: !widget.canEditInverter || _isInverterLocked,
                      enabled: widget.canEditInverter && !_isInverterLocked,
                      decoration: const InputDecoration(
                        labelText: 'Inverter Capacity (kW)',
                        hintText: 'e.g. 3 kW, 5 kW, 6 kW',
                        prefixIcon: Icon(Icons.bolt_rounded),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (!_isInverterLocked)
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: const ['2 kW', '3 kW', '5 kW', '6 kW', '8 kW', '10 kW']
                            .map((c) => ActionChip(
                                  label: Text(c, style: const TextStyle(fontSize: 11.5)),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: widget.canEditInverter && !_saving
                                      ? () => setState(() => _capacityCtrl.text = c)
                                      : null,
                                ))
                            .toList(),
                      ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _serialCtrl,
                            readOnly: !widget.canEditInverter || _isInverterLocked,
                            enabled: widget.canEditInverter && !_isInverterLocked,
                            onChanged: (_) => setState(() => _duplicateSerialError = null),
                            onEditingComplete: _checkSerialDuplicate,
                            decoration: const InputDecoration(
                              labelText: 'Inverter Serial Number',
                              prefixIcon: Icon(Icons.qr_code_2_rounded),
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        if (widget.canEditInverter && !_isInverterLocked) ...[
                          const SizedBox(width: 8),
                          SizedBox(
                            height: 54,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(backgroundColor: _navy),
                              onPressed: _saving ? null : _scanBarcodeOrQr,
                              icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                              label: const Text('Scan'),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_newJpegBytes != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.memory(
                          _newJpegBytes!,
                          height: 180,
                          width: double.infinity,
                          fit: BoxFit.cover,
                        ),
                      )
                    else if (_existingSignedPhotoUrl != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.network(
                          _existingSignedPhotoUrl!,
                          height: 180,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      ),
                    if (_newJpegBytes != null || _existingSignedPhotoUrl != null)
                      const SizedBox(height: 8),
                    if (widget.canEditInverter && !_isInverterLocked)
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _saving
                                  ? null
                                  : () => _captureOrPickJpeg(ImageSource.camera),
                              icon: const Icon(Icons.camera_alt_rounded, size: 18),
                              label: const Text('Camera Photo'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _saving
                                  ? null
                                  : () => _captureOrPickJpeg(ImageSource.gallery),
                              icon: const Icon(Icons.photo_library_outlined, size: 18),
                              label: const Text('Upload JPEG'),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),

            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: _emerald,
                padding: const EdgeInsets.symmetric(vertical: 15),
              ),
              onPressed: _saving ? null : _submitCombined,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.save_rounded),
              label: Text(
                _saving ? 'Saving Site Data...' : 'Save Customer Site Data',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusChip({
    required String label,
    required bool done,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: done ? const Color(0xFFD1FAE5) : const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: done ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: done ? const Color(0xFF065F46) : const Color(0xFF92400E)),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: done ? const Color(0xFF065F46) : const Color(0xFF92400E),
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorBox(String msg) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.red.shade200),
      ),
      child: Text(msg, style: const TextStyle(color: Colors.red, fontSize: 12.5)),
    );
  }

  Widget _sectionCard({
    required String title,
    required IconData icon,
    required Color accent,
    required Widget child,
  }) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.grey.shade300),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 15,
                  backgroundColor: accent.withValues(alpha: 0.12),
                  child: Icon(icon, size: 17, color: accent),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 18),
            child,
          ],
        ),
      ),
    );
  }
}
