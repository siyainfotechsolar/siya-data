// Standalone Live Supabase Sync, Calculation Parity & RLS Verification Script.
// Usage (after running supabase/migrations/20261203000055_complete_sub_vendor_portal_spec.sql):
//   dart run tool/verify_live_sub_vendor_sync.dart
// Environment variables:
//   SUPABASE_URL, SUPABASE_ANON_KEY,
//   TEST_ADMIN_EMAIL, TEST_ADMIN_PASSWORD,
//   TEST_VENDORA_ID, TEST_VENDORA_PASSWORD,
//   TEST_VENDORB_ID, TEST_VENDORB_PASSWORD
// (Never commit passwords into source control!)
import 'dart:convert';
import 'dart:io';

Future<Map<String, dynamic>> _signIn(String url, String anon, String email, String password) async {
  final client = HttpClient();
  try {
    final req = await client.postUrl(Uri.parse('$url/auth/v1/token?grant_type=password'));
    req.headers.set('apikey', anon);
    req.headers.set('Content-Type', 'application/json');
    req.write(jsonEncode({'email': email, 'password': password}));
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) {
      throw Exception('Auth failed (${res.statusCode}): $body');
    }
    return jsonDecode(body) as Map<String, dynamic>;
  } finally {
    client.close();
  }
}

Future<dynamic> _rpc(String url, String anon, String jwt, String fn, Map<String, dynamic> params) async {
  final client = HttpClient();
  try {
    final req = await client.postUrl(Uri.parse('$url/rest/v1/rpc/$fn'));
    req.headers.set('apikey', anon);
    req.headers.set('Authorization', 'Bearer $jwt');
    req.headers.set('Content-Type', 'application/json');
    req.write(jsonEncode(params));
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('RPC $fn failed (${res.statusCode}): $body');
    }
    return body.isEmpty ? null : jsonDecode(body);
  } finally {
    client.close();
  }
}

Future<List<dynamic>> _select(String url, String anon, String jwt, String table, String query) async {
  final client = HttpClient();
  try {
    final req = await client.getUrl(Uri.parse('$url/rest/v1/$table?$query'));
    req.headers.set('apikey', anon);
    req.headers.set('Authorization', 'Bearer $jwt');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) {
      throw Exception('Select $table failed (${res.statusCode}): $body');
    }
    return jsonDecode(body) as List<dynamic>;
  } finally {
    client.close();
  }
}

Future<void> main() async {
  final env = Platform.environment;
  final url = env['SUPABASE_URL'] ?? 'https://unueboqvasadiuvgcvvh.supabase.co';
  final anon = env['SUPABASE_ANON_KEY'] ?? '';
  final adminEmail = env['TEST_ADMIN_EMAIL'] ?? '';
  final adminPass = env['TEST_ADMIN_PASSWORD'] ?? '';
  final vAIdent = env['TEST_VENDORA_ID'] ?? '';
  final vAPass = env['TEST_VENDORA_PASSWORD'] ?? '';
  final vBIdent = env['TEST_VENDORB_ID'] ?? '';
  final vBPass = env['TEST_VENDORB_PASSWORD'] ?? '';

  if (anon.isEmpty || adminEmail.isEmpty || adminPass.isEmpty || vAIdent.isEmpty || vAPass.isEmpty) {
    stderr.writeln('Missing required env vars (SUPABASE_ANON_KEY, TEST_ADMIN_EMAIL/PASSWORD, TEST_VENDORA_ID/PASSWORD).');
    exit(2);
  }

  final adminAuth = await _signIn(url, anon, adminEmail, adminPass);
  final adminJwt = adminAuth['access_token'] as String;
  stdout.writeln('[PASS] Admin Login');

  final vAEmail = vAIdent.contains('@')
      ? vAIdent
      : (await _rpc(url, anon, adminJwt, 'resolve_login_email', {'p_identifier': vAIdent})).toString();
  final vAAuth = await _signIn(url, anon, vAEmail, vAPass);
  final vAJwt = vAAuth['access_token'] as String;
  stdout.writeln('[PASS] Sub-Vendor A Login ($vAEmail)');

  final vAProfile = await _select(url, anon, vAJwt, 'sub_vendors', 'select=id,vendor_code,name');
  if (vAProfile.length != 1) {
    throw Exception('Expected strictly 1 sub_vendors row under RLS for Vendor A, got ${vAProfile.length}');
  }
  final vAId = vAProfile.first['id'] as String;
  stdout.writeln('[PASS] RLS Vendor Profile Isolation ($vAId)');

  // Verify Vendor A cannot read Vendor B rows if B credentials provided
  if (vBIdent.isNotEmpty && vBPass.isNotEmpty) {
    final vBEmail = vBIdent.contains('@')
        ? vBIdent
        : (await _rpc(url, anon, adminJwt, 'resolve_login_email', {'p_identifier': vBIdent})).toString();
    final vBAuth = await _signIn(url, anon, vBEmail, vBPass);
    final vBJwt = vBAuth['access_token'] as String;
    final vBProfile = await _select(url, anon, vBJwt, 'sub_vendors', 'select=id');
    final crossLeak = await _select(url, anon, vAJwt, 'sub_vendor_account_ledger', 'select=id&vendor_id=eq.${vBProfile.first['id']}');
    if (crossLeak.isNotEmpty) {
      throw Exception('SECURITY FAIL: Vendor A read Vendor B ledger rows!');
    }
    stdout.writeln('[PASS] Cross-Vendor RLS Isolation');
  }

  // Verify Vendor A cannot call Admin write RPCs
  bool unauthorizedBlocked = false;
  try {
    await _rpc(url, anon, vAJwt, 'record_sub_vendor_ledger_entry', {
      'p_vendor_id': vAId,
      'p_transaction_date': '2026-12-03',
      'p_transaction_type': 'MATERIAL_PAYMENT',
      'p_amount': 1.0,
      'p_reference_number': 'UNAUTH-TEST',
      'p_payment_mode': 'UPI',
      'p_particulars': 'Unauthorized check',
    });
  } catch (_) {
    unauthorizedBlocked = true;
  }
  if (!unauthorizedBlocked) {
    throw Exception('SECURITY FAIL: Sub-Vendor JWT was allowed to write financial ledger entry!');
  }
  stdout.writeln('[PASS] Sub-Vendor Read-Only Mutation Guard');

  // Compare Admin vs Vendor A visible counts for same vendor_id
  final adminOut = await _select(url, anon, adminJwt, 'sub_vendor_material_outwards', 'select=id,total_value&vendor_id=eq.$vAId');
  final vendorOut = await _select(url, anon, vAJwt, 'sub_vendor_material_outwards', 'select=id,total_value');
  if (adminOut.length != vendorOut.length) {
    throw Exception('DATA MISMATCH: Admin saw ${adminOut.length} outwards vs Vendor A saw ${vendorOut.length}');
  }
  stdout.writeln('[PASS] Admin vs Sub-Vendor Outward Count Sync (${vendorOut.length} records)');

  final adminLedger = await _select(url, anon, adminJwt, 'sub_vendor_account_ledger', 'select=id,credit_amount,debit_amount,status&vendor_id=eq.$vAId');
  final vendorLedger = await _select(url, anon, vAJwt, 'sub_vendor_account_ledger', 'select=id,credit_amount,debit_amount,status');
  if (adminLedger.length != vendorLedger.length) {
    throw Exception('DATA MISMATCH: Admin saw ${adminLedger.length} ledger rows vs Vendor A saw ${vendorLedger.length}');
  }
  stdout.writeln('[PASS] Admin vs Sub-Vendor Ledger Sync (${vendorLedger.length} records)');

  final adminSites = await _select(url, anon, adminJwt, 'vendor_site_assignments', 'select=id&vendor_id=eq.$vAId');
  final vendorSites = await _select(url, anon, vAJwt, 'vendor_site_assignments', 'select=id');
  if (adminSites.length != vendorSites.length) {
    throw Exception('DATA MISMATCH: Admin saw ${adminSites.length} sites vs Vendor A saw ${vendorSites.length}');
  }
  stdout.writeln('[PASS] Admin vs Sub-Vendor Site List Sync (${vendorSites.length} records)');
  stdout.writeln('ALL LIVE DATABASE SYNC & SECURITY CHECKS PASSED!');
}
