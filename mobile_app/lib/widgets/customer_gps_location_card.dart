import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/record_service.dart';
import '../services/site_gps_capture_service.dart';

typedef SiteGpsSaveCallback = Future<ConsumerRecord> Function({
  required double latitude,
  required double longitude,
  double? accuracyMeters,
  required String source,
});

class CustomerGpsLocationCard extends StatefulWidget {
  final ConsumerRecord record;
  final bool canEdit;
  final ValueChanged<ConsumerRecord> onRecordUpdated;
  final Future<SiteGpsCaptureResult> Function()? captureOverrideForTesting;
  final SiteGpsSaveCallback? saveOverrideForTesting;
  final Future<void> Function(String text)? shareOverrideForTesting;

  const CustomerGpsLocationCard({
    super.key,
    required this.record,
    this.canEdit = true,
    required this.onRecordUpdated,
    this.captureOverrideForTesting,
    this.saveOverrideForTesting,
    this.shareOverrideForTesting,
  });

  @override
  State<CustomerGpsLocationCard> createState() => _CustomerGpsLocationCardState();
}

class _CustomerGpsLocationCardState extends State<CustomerGpsLocationCard> {
  bool _isCapturing = false;
  bool _isSaving = false;

  Future<void> _openUrl(String url, String fallbackError) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(fallbackError), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _shareLocation({bool viaWhatsApp = false}) async {
    final r = widget.record;
    if (!r.hasSiteGps) return;
    final msg = SiteGpsHelper.buildShareLocationMessage(
      customerName: r.name,
      consumerNo: r.consumerNo,
      mobile: r.mobile,
      village: r.displayVillage,
      address: r.address,
      latitude: r.siteLatitude!,
      longitude: r.siteLongitude!,
    );

    if (widget.shareOverrideForTesting != null) {
      await widget.shareOverrideForTesting!(msg);
      return;
    }

    if (viaWhatsApp) {
      final waUrl = 'https://wa.me/?text=${Uri.encodeComponent(msg)}';
      await _openUrl(waUrl, 'Unable to open WhatsApp on this device.');
      return;
    }

    await SharePlus.instance.share(
      ShareParams(
        text: msg,
        subject: 'SIYA ONE Site Location - ${r.name}',
      ),
    );
  }

  Future<void> _captureAndConfirmGps() async {
    if (_isCapturing || _isSaving) return;
    setState(() => _isCapturing = true);
    try {
      final res = widget.captureOverrideForTesting != null
          ? await widget.captureOverrideForTesting!()
          : await SiteGpsCaptureService.captureLiveGps();
      if (!mounted) return;
      setState(() => _isCapturing = false);
      await _showConfirmGpsSheet(
        latitude: res.latitude,
        longitude: res.longitude,
        accuracyMeters: res.accuracyMeters,
        source: 'gps',
      );
    } on SiteGpsPermissionException catch (e) {
      if (!mounted) return;
      setState(() => _isCapturing = false);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Location Permission / GPS'),
          content: Text(e.message),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _openManualLocationSheet();
              },
              child: const Text('Manual Location'),
            ),
            if (e.isServiceDisabled || e.isPermanentlyDenied)
              FilledButton(
                onPressed: () async {
                  Navigator.pop(ctx);
                  if (e.isServiceDisabled) {
                    await SiteGpsCaptureService.openLocationSettings();
                  } else {
                    await SiteGpsCaptureService.openAppSettings();
                  }
                },
                child: const Text('Open Settings'),
              )
            else
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('OK'),
              ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isCapturing = false);
      final errText = e.toString().replaceAll('Exception: ', '');
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('GPS Capture Failed'),
          content: Text(errText),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _openManualLocationSheet();
              },
              child: const Text('Manual Selection'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                _captureAndConfirmGps();
              },
              child: const Text('Retry GPS'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _showConfirmGpsSheet({
    required double latitude,
    required double longitude,
    double? accuracyMeters,
    required String source,
  }) async {
    final mapUrl = SiteGpsHelper.buildGoogleMapsViewUrl(latitude, longitude);
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const CircleAvatar(
                  backgroundColor: Color(0xFFD1FAE5),
                  child: Icon(Icons.my_location_rounded, color: Color(0xFF059669)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Verify Captured Site GPS',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        SiteGpsHelper.accuracyQualityLabel(accuracyMeters, source: source),
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF059669),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Customer: ${widget.record.name}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text('Latitude: ${SiteGpsHelper.formatCoordinate(latitude)}'),
                  Text('Longitude: ${SiteGpsHelper.formatCoordinate(longitude)}'),
                  if (accuracyMeters != null)
                    Text('GPS Accuracy: ±${accuracyMeters.toStringAsFixed(1)} meters'),
                ],
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _openUrl(mapUrl, 'Could not open Google Maps.'),
              icon: const Icon(Icons.map_outlined, size: 18),
              label: const Text('Verify Pin in Google Maps'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF059669)),
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Save Site Location'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      await _persistGps(
        latitude: latitude,
        longitude: longitude,
        accuracyMeters: accuracyMeters,
        source: source,
      );
    }
  }

  Future<void> _openManualLocationSheet() async {
    final formKey = GlobalKey<FormState>();
    final pasteCtrl = TextEditingController();
    final latCtrl = TextEditingController(
      text: widget.record.siteLatitude != null
          ? SiteGpsHelper.formatCoordinate(widget.record.siteLatitude!)
          : '',
    );
    final lngCtrl = TextEditingController(
      text: widget.record.siteLongitude != null
          ? SiteGpsHelper.formatCoordinate(widget.record.siteLongitude!)
          : '',
    );

    final result = await showModalBottomSheet<({double lat, double lng})>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            18,
            20,
            MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Manual Site Location Selection',
                    style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Paste a Google Maps link or enter Latitude & Longitude directly.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pasteCtrl,
                    decoration: InputDecoration(
                      labelText: 'Paste Google Maps Link or "Lat, Lng"',
                      hintText: 'e.g. 21.145800, 74.789100 or Google Maps URL',
                      border: const OutlineInputBorder(),
                      isDense: true,
                      suffixIcon: TextButton(
                        onPressed: () {
                          final parsed = SiteGpsHelper.parseCoordinatesInput(pasteCtrl.text);
                          if (parsed == null) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                content: Text('Could not detect coordinates in pasted text.'),
                                backgroundColor: Colors.orange,
                              ),
                            );
                            return;
                          }
                          setS(() {
                            latCtrl.text = SiteGpsHelper.formatCoordinate(parsed.latitude);
                            lngCtrl.text = SiteGpsHelper.formatCoordinate(parsed.longitude);
                          });
                        },
                        child: const Text('Extract'),
                      ),
                    ),
                    onChanged: (v) {
                      final parsed = SiteGpsHelper.parseCoordinatesInput(v);
                      if (parsed != null) {
                        setS(() {
                          latCtrl.text = SiteGpsHelper.formatCoordinate(parsed.latitude);
                          lngCtrl.text = SiteGpsHelper.formatCoordinate(parsed.longitude);
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: latCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            signed: true,
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Latitude *',
                            hintText: 'e.g. 21.145800',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          validator: (v) {
                            final d = double.tryParse((v ?? '').trim());
                            if (d == null || d < -90 || d > 90) return 'Invalid Lat';
                            return null;
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: lngCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            signed: true,
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Longitude *',
                            hintText: 'e.g. 74.789100',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          validator: (v) {
                            final d = double.tryParse((v ?? '').trim());
                            if (d == null || d < -180 || d > 180) return 'Invalid Lng';
                            return null;
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () {
                      final lat = double.tryParse(latCtrl.text.trim());
                      final lng = double.tryParse(lngCtrl.text.trim());
                      final err = SiteGpsHelper.validateCoordinates(
                        latitude: lat,
                        longitude: lng,
                        isManual: true,
                      );
                      if (err != null) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(content: Text(err), backgroundColor: Colors.red),
                        );
                        return;
                      }
                      _openUrl(
                        SiteGpsHelper.buildGoogleMapsViewUrl(lat!, lng!),
                        'Could not open Google Maps.',
                      );
                    },
                    icon: const Icon(Icons.map_outlined, size: 18),
                    label: const Text('Check Pin on Google Maps'),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
                    onPressed: () {
                      if (!formKey.currentState!.validate()) return;
                      final lat = double.tryParse(latCtrl.text.trim());
                      final lng = double.tryParse(lngCtrl.text.trim());
                      final err = SiteGpsHelper.validateCoordinates(
                        latitude: lat,
                        longitude: lng,
                        isManual: true,
                      );
                      if (err != null) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(content: Text(err), backgroundColor: Colors.red),
                        );
                        return;
                      }
                      Navigator.pop(ctx, (lat: lat!, lng: lng!));
                    },
                    icon: const Icon(Icons.save_rounded, size: 18),
                    label: const Text('Save Manual Location'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    pasteCtrl.dispose();
    latCtrl.dispose();
    lngCtrl.dispose();

    if (result != null) {
      await _persistGps(
        latitude: result.lat,
        longitude: result.lng,
        accuracyMeters: null,
        source: 'manual',
      );
    }
  }

  Future<void> _persistGps({
    required double latitude,
    required double longitude,
    double? accuracyMeters,
    required String source,
  }) async {
    setState(() => _isSaving = true);
    try {
      final ConsumerRecord updated;
      if (widget.saveOverrideForTesting != null) {
        updated = await widget.saveOverrideForTesting!(
          latitude: latitude,
          longitude: longitude,
          accuracyMeters: accuracyMeters,
          source: source,
        );
      } else {
        updated = await MobileRecordService.updateCustomerGpsLocation(
          record: widget.record,
          latitude: latitude,
          longitude: longitude,
          accuracyMeters: accuracyMeters,
          source: source,
        );
      }
      if (!mounted) return;
      widget.onRecordUpdated(updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Site GPS location saved successfully.'),
          backgroundColor: Color(0xFF059669),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceAll('Exception: ', '')),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = widget.record;
    final hasGps = r.hasSiteGps;
    final mapUrl = r.googleMapsViewUrl;
    final navUrl = r.googleMapsNavigateUrl;
    final dtStr = r.siteGpsCapturedAt != null
        ? DateFormat('dd/MM/yyyy hh:mm a').format(r.siteGpsCapturedAt!.toLocal())
        : null;

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: (hasGps ? const Color(0xFF059669) : const Color(0xFF0284C7))
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.location_on_rounded,
                    color: hasGps ? const Color(0xFF059669) : const Color(0xFF0284C7),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Customer Site GPS Location',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: (hasGps ? const Color(0xFF059669) : const Color(0xFFD97706))
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    hasGps
                        ? SiteGpsHelper.accuracyQualityLabel(
                            r.siteGpsAccuracyMeters,
                            source: r.siteGpsSource,
                          )
                        : 'Not Captured',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: hasGps ? const Color(0xFF059669) : const Color(0xFFD97706),
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 20),

            _infoRow('Customer Name', r.name),
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const SizedBox(
                    width: 112,
                    child: Text(
                      'Mobile Number',
                      style: TextStyle(fontSize: 12, color: Colors.black54, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      (r.mobile?.trim().isNotEmpty == true) ? r.mobile! : '—',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (SiteGpsHelper.buildPhoneDialUrl(r.mobile) != null)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF059669),
                        foregroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      ),
                      onPressed: () => _openUrl(
                        SiteGpsHelper.buildPhoneDialUrl(r.mobile)!,
                        'Unable to open phone dialer.',
                      ),
                      icon: const Icon(Icons.call, size: 15),
                      label: const Text('Call', style: TextStyle(fontSize: 12)),
                    ),
                ],
              ),
            ),
            _infoRow('Village', r.displayVillage),
            _infoRow('Site Address', (r.address?.trim().isNotEmpty == true) ? r.address! : '—'),

            if (hasGps) ...[
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Latitude: ${SiteGpsHelper.formatCoordinate(r.siteLatitude!)}',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            'Longitude: ${SiteGpsHelper.formatCoordinate(r.siteLongitude!)}',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: () => _openUrl(mapUrl!, 'Could not open Google Maps.'),
                      child: Row(
                        children: [
                          const Icon(Icons.link_rounded, size: 16, color: Color(0xFF047857)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              mapUrl!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF047857),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Copy Google Maps Link',
                            icon: const Icon(Icons.copy_rounded, size: 15, color: Color(0xFF047857)),
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: mapUrl));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Google Maps link copied!')),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    if (dtStr != null || (r.siteGpsCapturedByName?.isNotEmpty == true)) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Saved${dtStr != null ? " on $dtStr" : ""}'
                        '${(r.siteGpsCapturedByName?.isNotEmpty == true) ? " by ${r.siteGpsCapturedByName}" : ""}',
                        style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                    onPressed: () => _openUrl(mapUrl, 'Could not open Google Maps.'),
                    icon: const Icon(Icons.map_rounded, size: 17),
                    label: const Text('View on Map'),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF059669)),
                    onPressed: () => _openUrl(navUrl!, 'Could not start Google Maps navigation.'),
                    icon: const Icon(Icons.directions_rounded, size: 17),
                    label: const Text('Navigate'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _shareLocation(viaWhatsApp: false),
                    icon: const Icon(Icons.share_rounded, size: 17),
                    label: const Text('Share Location'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _shareLocation(viaWhatsApp: true),
                    icon: const Icon(Icons.chat_rounded, size: 17, color: Color(0xFF16A34A)),
                    label: const Text('WhatsApp'),
                  ),
                ],
              ),
            ] else ...[
              const SizedBox(height: 6),
              Text(
                'No site GPS coordinates saved yet. Capture live GPS during site visit or select manually.',
                style: TextStyle(fontSize: 12.5, color: theme.colorScheme.onSurfaceVariant),
              ),
            ],

            if (widget.canEdit) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0F2D69),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      onPressed: (_isCapturing || _isSaving) ? null : _captureAndConfirmGps,
                      icon: (_isCapturing || _isSaving)
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.my_location_rounded, size: 18),
                      label: Text(
                        _isCapturing
                            ? 'Capturing GPS...'
                            : (hasGps ? 'Update GPS Location' : 'Capture GPS Location'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      onPressed: (_isCapturing || _isSaving) ? null : _openManualLocationSheet,
                      icon: const Icon(Icons.edit_location_alt_outlined, size: 18),
                      label: const Text('Manual'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              '$label:',
              style: const TextStyle(fontSize: 12.5, color: Colors.grey, fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
