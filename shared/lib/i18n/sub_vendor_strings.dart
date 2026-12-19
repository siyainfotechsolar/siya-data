/// Bilingual English & Marathi dictionary for the SIYA ONE Sub-Vendor Portal.
enum SubVendorLanguage {
  english('en', 'English', 'EN'),
  marathi('mr', 'मराठी', 'MR');

  final String code;
  final String displayName;
  final String shortCode;
  const SubVendorLanguage(this.code, this.displayName, this.shortCode);

  static SubVendorLanguage fromCode(String? code) {
    return code?.toLowerCase() == 'mr' ? SubVendorLanguage.marathi : SubVendorLanguage.english;
  }
}

class SubVendorStrings {
  final SubVendorLanguage language;
  const SubVendorStrings(this.language);

  bool get isMr => language == SubVendorLanguage.marathi;

  String t(String en, String mr) => isMr ? mr : en;

  String get portalSubtitle => t('SIYA ONE — SUB VENDOR PORTAL', 'सिया वन — सब-व्हेंडर पोर्टल');
  String get dashboard => t('Dashboard', 'डॅशबोर्ड');
  String get mySites => t('My Sites', 'माझ्या साइट्स');
  String get materialOutward => t('Material Outward', 'मटेरियल आउटवर्ड');
  String get payments => t('Payments', 'पेमेंट्स');
  String get customerPayments => t('Customer Payments', 'ग्राहक पेमेंट्स');
  String get customerPaymentsReadOnlyNote => t(
    'Read-only customer receipts for your assigned sites. Kept completely separate from your Material & Advance Ledger.',
    'तुमच्या नेमलेल्या साइट्सच्या ग्राहकांचे पेमेंट तपशील (फक्त पाहण्यासाठी). हे मटेरियल व अ‍ॅडव्हान्स खात्यापासून पूर्णपणे वेगळे ठेवले आहेत.',
  );
  String get ledger => t('Account Ledger', 'खाते खातेवही');
  String get monthlyStatement => t('Monthly Statement', 'मासिक विवरणपत्र');
  String get notifications => t('Notifications', 'सूचना');
  String get queries => t('Disputes / Queries', 'तक्रारी / प्रश्न');
  String get myProfile => t('My Profile', 'माझी माहिती');

  // KPI / Summary Cards
  String get totalAssignedSites => t('Total Assigned Sites', 'एकूण नेमलेल्या साइट्स');
  String get totalMaterialReceived => t('Total Material Received', 'एकूण मिळालेले मटेरियल');
  String get totalMaterialValue => t('Total Material Value', 'एकूण मटेरियल मूल्य');
  String get totalGst => t('Total GST', 'एकूण जीएसटी');
  String get totalPaymentReceived => t('Total Payment Received', 'एकूण जमा पेमेंट');
  String get materialReceivableBalance => t('Material Receivable Balance', 'मटेरियल येणे बाकी');
  String get advanceDepositBalance => t('Advance / Deposit Balance', 'अ‍ॅडव्हान्स / डिपॉझिट शिल्लक');
  String get pendingBalanceSummary => t('Amount Pending & Balance Summary', 'बाकी रक्कम व शिल्लक तपशील');
  String get finalSettlementBalance => t('Final Net Balance', 'अखेरची निव्वळ शिल्लक');
  String get netPayableToVendor => t('Payable to You', 'तुम्हाला देणे बाकी');
  String get recoverableFromVendor => t('Pending / Recoverable from You', 'तुमच्याकडून येणे बाकी');
  String get gstInputVsOutputTitle => t('GST Input vs Output & Payable', 'जीएसटी इनपुट, आउटपुट व देय रक्कम');
  String get gstInputGiven => t('Input GST (ITC Given)', 'दिलेले जीएसटी इनपुट (ITC)');
  String get outputGstLiability => t('Output GST (70:30 Quotation)', 'आउटपुट जीएसटी (७०:३० कोटेशन)');
  String get netGstToPay => t('Net GST Payable (Output - Input)', 'भरावी लागणारी निव्वळ जीएसटी');
  String get excessInputCredit => t('Excess Input GST Credit', 'शिल्लक इनपुट जीएसटी क्रेडिट');
  String get perKwChargesStatement => t('Per-kW Charges Statement', 'प्रती kW शुल्क विवरणपत्र');
  String get perKwRate => t('Rate / kW', 'दर / kW');
  String get totalPerKwCharges => t('Total Per-kW Charges', 'एकूण प्रती kW शुल्क');

  // Ledger Sections
  String get materialAccount => t('A. Material Account', 'अ. मटेरियल खाते');
  String get advanceAccount => t('B. Advance / Deposit Account', 'ब. अ‍ॅडव्हान्स / डिपॉझिट खाते');
  String get netOutstanding => t('C. Net Outstanding', 'क. निव्वळ शिल्लक');
  String get openingMaterialReceivable => t('Opening Material Receivable', 'प्रारंभिक मटेरियल येणे बाकी');
  String get closingMaterialReceivable => t('Closing Material Receivable', 'अखेरची मटेरियल येणे बाकी');
  String get openingAdvanceBalance => t('Opening Advance Balance', 'प्रारंभिक अ‍ॅडव्हान्स शिल्लक');
  String get advanceGiven => t('Advance Given', 'दिलेला अ‍ॅडव्हान्स');
  String get advanceRefundReceived => t('Advance / Deposit Refund Received', 'अ‍ॅडव्हान्स / डिपॉझिट परतावा जमा');
  String get closingAdvanceBalance => t('Closing Advance Balance', 'अखेरची अ‍ॅडव्हान्स शिल्लक');
  String get receivableLabel => t('Receivable from Sub-Vendor', 'सब-व्हेंडरकडून येणे बाकी');
  String get payableLabel => t('Payable / Credit Balance', 'जमा शिल्लक / देणे');

  // Material & GST
  String get taxableValue => t('Taxable Amount', 'करपात्र रक्कम');
  String get finalAmount => t('Final Amount', 'एकूण अंतिम रक्कम');
  String get intraState => t('Intra-State (CGST + SGST)', 'राज्यांतर्गत (CGST + SGST)');
  String get interState => t('Inter-State (IGST)', 'आंतरराज्यीय (IGST)');
  String get gstDisclaimer => t(
    'Note: Recording GST breakdown does not by itself constitute issuance of a formal GST tax invoice.',
    'टीप: जीएसटी तपशील नोंदविल्याने स्वतंत्र जीएसटी टॅक्स इनव्हॉइस जारी झाले असे आपोआप मानले जात नाही.',
  );

  // Actions & Profile
  String get changePassword => t('Change Password', 'पासवर्ड बदला');
  String get contactAdmin => t('Contact Admin', 'अ‍ॅडमिनशी संपर्क साधा');
  String get logout => t('Logout', 'लॉगआउट');
  String get downloadPdf => t('Download PDF', 'पीडीएफ डाउनलोड');
  String get downloadExcel => t('Download Excel', 'एक्सेल डाउनलोड');
  String get raiseQuery => t('Raise Query / Dispute', 'तक्रार / प्रश्न नोंदवा');
  String get markAllRead => t('Mark all read', 'सर्व वाचले म्हणून खूण करा');
  String get lastLogin => t('Last Login', 'शेवटचे लॉगिन');
  String get accountStatus => t('Account Status', 'खाते स्थिती');
  String get active => t('Active', 'सक्रिय');
  String get cancelled => t('Cancelled', 'रद्द केलेले');

  // Customer Receivables Separate Accounts
  String get customerReceivablesSection =>
      t('Customer Receivables (Separate Accounts)', 'ग्राहक येणे बाकी (स्वतंत्र खाती)');
  String get totalReceivables => t('Total Receivables', 'एकूण येणे बाकी');
  String get totalOverdue => t('Total Overdue', 'एकूण थकीत (Overdue)');
  String get marginReceipt => t('Margin Receipt', 'मार्जिन पावती (१०%)');
  String get customerCash => t('Customer Cash', 'ग्राहक रोख / कॅश');
  String get loanAccount => t('Loan Account', 'बँक कर्ज खाते');
  String get otherReceivables => t('Other Receivables', 'इतर येणे बाकी');
  String get loanDisbursed => t('Disbursed', 'वितरित (Disbursed)');
  String get adminReviewFlagged => t('Needs Admin Review', 'अ‍ॅडमिन तपासणी बाकी');

  // Cumulative Issued Material Summary (Till Today)
  String get issuedMaterialCountsTitle =>
      t('Total Material Issued (Till Today)', 'आजपर्यंत दिलेले एकूण मटेरियल');
  String get issuedMaterialCountsSubtitle =>
      t('Individual + Bulk Outward (Net of Returns)', 'वैयक्तिक + बल्क आउटवर्ड (परतावा वजा)');
  String get catSolarPanels => t('Solar Panels', 'सोलर पॅनेल');
  String get catInverters => t('Inverters', 'इन्व्हर्टर');
  String get catAcdbDcdb => t('ACDB / DCDB', 'ACDB / DCDB');
  String get catCables => t('Cables', 'केबल्स');
  String get catGiStructure => t('GI Structure', 'GI स्ट्रक्चर');
  String get catOtherMaterials => t('Other Materials', 'इतर मटेरियल');
}
