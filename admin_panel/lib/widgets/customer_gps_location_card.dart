import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/record_service.dart';

class WebCustomerGpsLocationCard extends StatefulWidget {
  final ConsumerRecord record;
  final bool canEdit;
  final ValueChanged<ConsumerRecord> onRecordUpdated;

  const WebCustomerGpsLocationCard({
    super.key,
    required this.record,
    required this.canEdit,
    required this.onRecordUpdated,
  });

  @override
  State<WebCustomerGpsLocationCard> createState() => _WebCustomerGpsLocationCardState();
}

class _WebCustomerGpsLocationCardState extends State<WebCustomerGpsLocationCard> {
  bool _isSaving = false;

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _shareViaWhatsApp() async {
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
    await _openUrl('https://wa.me/?text=${Uri.encodeComponent(msg)}');
  }

  void _copyShareMessage() {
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
    Clipboard.setData(ClipboardData(text: msg));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Site location message copied to clipboard!'),
        backgroundColor: Color(0xFF059669),
      ),
    );
  }

  Future<void> _openManualCoordinatesDialog() async {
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

    final res = await showDialog<({double lat, double lng})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Update Customer Site GPS Coordinates'),
          content: SizedBox(
            width: 440,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'Tip: Capture live site GPS from the SIYA ONE Android App during site visit, or paste a Google Maps pin / coordinates below.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF1E3A8A)),
                    ),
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
                          if (parsed != null) {
                            setS(() {
                              latCtrl.text = SiteGpsHelper.formatCoordinate(parsed.latitude);
                              lngCtrl.text = SiteGpsHelper.formatCoordinate(parsed.longitude);
                            });
                          }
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
                          decoration: const InputDecoration(
                            labelText: 'Latitude *',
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
                          decoration: const InputDecoration(
                            labelText: 'Longitude *',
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
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            OutlinedButton.icon(
              onPressed: () {
                final lat = double.tryParse(latCtrl.text.trim());
                final lng = double.tryParse(lngCtrl.text.trim());
                if (SiteGpsHelper.validateCoordinates(
                      latitude: lat,
                      longitude: lng,
                      isManual: true,
                    ) !=
                    null) {
                  return;
                }
                _openUrl(SiteGpsHelper.buildGoogleMapsViewUrl(lat!, lng!));
              },
              icon: const Icon(Icons.map_outlined, size: 16),
              label: const Text('Check Pin'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF059669)),
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                final lat = double.tryParse(latCtrl.text.trim());
                final lng = double.tryParse(lngCtrl.text.trim());
                if (SiteGpsHelper.validateCoordinates(
                      latitude: lat,
                      longitude: lng,
                      isManual: true,
                    ) !=
                    null) {
                  return;
                }
                Navigator.pop(ctx, (lat: lat!, lng: lng!));
              },
              icon: const Icon(Icons.save_rounded, size: 16),
              label: const Text('Save Location'),
            ),
          ],
        ),
      ),
    );

    pasteCtrl.dispose();
    latCtrl.dispose();
    lngCtrl.dispose();

    if (res == null) return;
    setState(() => _isSaving = true);
    try {
      final updated = await RecordService.updateCustomerGpsLocation(
        record: widget.record,
        latitude: res.lat,
        longitude: res.lng,
        source: 'manual',
      );
      if (mounted) {
        widget.onRecordUpdated(updated);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Site GPS coordinates updated.'),
            backgroundColor: Color(0xFF059669),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.record;
    final hasGps = r.hasSiteGps;
    final mapUrl = r.googleMapsViewUrl;
    final navUrl = r.googleMapsNavigateUrl;
    final dtStr = r.siteGpsCapturedAt != null
        ? DateFormat('dd/MM/yyyy hh:mm a').format(r.siteGpsCapturedAt!.toLocal())
        : null;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: hasGps ? const Color(0xFFA7F3D0) : const Color(0xFFE2E8F0)),
      ),
      color: hasGps ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.location_on_rounded,
                  color: hasGps ? const Color(0xFF059669) : const Color(0xFF64748B),
                  size: 20,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Customer Site GPS Location & Sharing',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    hasGps
                        ? SiteGpsHelper.accuracyQualityLabel(
                            r.siteGpsAccuracyMeters,
                            source: r.siteGpsSource,
                          )
                        : 'GPS Not Captured',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: hasGps ? const Color(0xFF065F46) : const Color(0xFF92400E),
                    ),
                  ),
                  backgroundColor: hasGps ? const Color(0xFFD1FAE5) : const Color(0xFFFEF3C7),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 18,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Customer: ${r.name}', style: const TextStyle(fontSize: 12.5)),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Mobile: ${r.mobile ?? "—"}', style: const TextStyle(fontSize: 12.5)),
                    if (SiteGpsHelper.buildPhoneDialUrl(r.mobile) != null) ...[
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: () => _openUrl(SiteGpsHelper.buildPhoneDialUrl(r.mobile)!),
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFECFDF5),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: const Color(0xFF10B981)),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.call, size: 13, color: Color(0xFF059669)),
                              SizedBox(width: 4),
                              Text(
                                'Call',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF059669),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                Text('Village: ${r.displayVillage}', style: const TextStyle(fontSize: 12.5)),
                Text('Address: ${r.address ?? "—"}', style: const TextStyle(fontSize: 12.5)),
              ],
            ),
            if (hasGps) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 18,
                runSpacing: 4,
                children: [
                  Text(
                    'Latitude: ${SiteGpsHelper.formatCoordinate(r.siteLatitude!)}',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  Text(
                    'Longitude: ${SiteGpsHelper.formatCoordinate(r.siteLongitude!)}',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  if (dtStr != null)
                    Text('Captured: $dtStr', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                ],
              ),
              const SizedBox(height: 6),
              InkWell(
                onTap: () => _openUrl(mapUrl!),
                child: Text(
                  mapUrl!,
                  style: const TextStyle(
                    color: Color(0xFF047857),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (hasGps) ...[
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                    onPressed: () => _openUrl(mapUrl!),
                    icon: const Icon(Icons.map_rounded, size: 16),
                    label: const Text('Open Google Maps'),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF059669)),
                    onPressed: () => _openUrl(navUrl!),
                    icon: const Icon(Icons.directions_rounded, size: 16),
                    label: const Text('Navigate'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _shareViaWhatsApp,
                    icon: const Icon(Icons.chat_rounded, size: 16, color: Color(0xFF16A34A)),
                    label: const Text('Share via WhatsApp'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _copyShareMessage,
                    icon: const Icon(Icons.share_rounded, size: 16),
                    label: const Text('Copy Share Info'),
                  ),
                ],
                if (widget.canEdit)
                  OutlinedButton.icon(
                    onPressed: _isSaving ? null : _openManualCoordinatesDialog,
                    icon: const Icon(Icons.edit_location_alt_outlined, size: 16),
                    label: Text(hasGps ? 'Update Coordinates' : 'Enter Coordinates / Map Link'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
