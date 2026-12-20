import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';

void main() {
  group('SubVendorCumulativeMaterialCounts — Centralized Calculation Tests', () {
    test('Combines Individual & Bulk Material Outwards across all 6 categories, deduplicates, excludes cancelled & receipt acks, subtracts returns, and isolates vendors', () {
      final asOf = DateTime(2026, 12, 19);

      final bulkOutwards = <SubVendorMaterialOutward>[
        // Bulk outward #1 for Vendor A (Active, from beginning)
        SubVendorMaterialOutward(
          id: 'out-1',
          outwardNumber: 'OUT-001',
          vendorId: 'vnd-a',
          vendorName: 'Vendor A',
          outwardDate: DateTime(2026, 10, 5),
          status: 'Active',
          items: const [
            SubVendorMaterialOutwardItem(
              id: 'oi-1',
              outwardId: 'out-1',
              materialName: 'Solar PV Modules (550Wp TopCon Bifacial)',
              unit: 'NOS',
              quantity: 12,
            ),
            SubVendorMaterialOutwardItem(
              id: 'oi-2',
              outwardId: 'out-1',
              materialName: 'Solar Inverter 5 kW 3-Phase',
              unit: 'NOS',
              quantity: 2,
            ),
            SubVendorMaterialOutwardItem(
              id: 'oi-3',
              outwardId: 'out-1',
              materialName: 'ACDB & DCDB Distribution Box Set',
              unit: 'SETS',
              quantity: 2,
            ),
            SubVendorMaterialOutwardItem(
              id: 'oi-4',
              outwardId: 'out-1',
              materialName: 'Solar DC Cable 4 sq.mm (Polycab)',
              unit: 'METER',
              quantity: 150,
            ),
            SubVendorMaterialOutwardItem(
              id: 'oi-5',
              outwardId: 'out-1',
              materialName: 'GI Mounting Structure (Tin Shed / RCC Elevated)',
              unit: 'SETS',
              quantity: 2,
            ),
            SubVendorMaterialOutwardItem(
              id: 'oi-6',
              outwardId: 'out-1',
              materialName: 'Chemical Earthing Kit (3 Electrodes + Compound)',
              unit: 'SETS',
              quantity: 3,
            ),
          ],
        ),
        // Duplicate copy of out-1 (must NOT double count)
        SubVendorMaterialOutward(
          id: 'out-1',
          outwardNumber: 'OUT-001',
          vendorId: 'vnd-a',
          vendorName: 'Vendor A',
          outwardDate: DateTime(2026, 10, 5),
          status: 'Active',
          items: const [
            SubVendorMaterialOutwardItem(
              id: 'oi-1',
              outwardId: 'out-1',
              materialName: 'Solar PV Modules (550Wp TopCon Bifacial)',
              unit: 'NOS',
              quantity: 12,
            ),
          ],
        ),
        // Cancelled Bulk outward for Vendor A (must be EXCLUDED)
        SubVendorMaterialOutward(
          id: 'out-cancelled',
          outwardNumber: 'OUT-002',
          vendorId: 'vnd-a',
          vendorName: 'Vendor A',
          outwardDate: DateTime(2026, 11, 1),
          status: 'Cancelled',
          items: const [
            SubVendorMaterialOutwardItem(
              id: 'oi-c1',
              outwardId: 'out-cancelled',
              materialName: 'Solar PV Modules (550Wp)',
              unit: 'NOS',
              quantity: 100,
            ),
          ],
        ),
        // Future-dated outward (after asOfDate -> excluded)
        SubVendorMaterialOutward(
          id: 'out-future',
          outwardNumber: 'OUT-099',
          vendorId: 'vnd-a',
          vendorName: 'Vendor A',
          outwardDate: DateTime(2026, 12, 25),
          status: 'Active',
          items: const [
            SubVendorMaterialOutwardItem(
              id: 'oi-f1',
              outwardId: 'out-future',
              materialName: 'Solar Inverter 3.3 kW',
              unit: 'NOS',
              quantity: 10,
            ),
          ],
        ),
        // Vendor B outward (must NOT leak to Vendor A)
        SubVendorMaterialOutward(
          id: 'out-b1',
          outwardNumber: 'OUT-B01',
          vendorId: 'vnd-b',
          vendorName: 'Vendor B',
          outwardDate: DateTime(2026, 12, 10),
          status: 'Active',
          items: const [
            SubVendorMaterialOutwardItem(
              id: 'oi-b1',
              outwardId: 'out-b1',
              materialName: 'Solar PV Modules (550Wp)',
              unit: 'NOS',
              quantity: 50,
            ),
          ],
        ),
      ];

      final siteMaterials = <VendorMaterialTransaction>[
        // Individual site issue: Solar Panels (+6) -> total panels issued 18
        VendorMaterialTransaction(
          id: 'vmt-1',
          assignmentId: 'asg-1',
          vendorId: 'vnd-a',
          customerId: 'cust-1',
          transactionType: 'ISSUE',
          entryKind: 'ISSUE',
          transactionDate: DateTime(2026, 11, 15),
          itemName: '550Wp Mono PERC Solar Panel',
          itemCategory: 'SOLAR_PANEL',
          quantity: 6,
          unit: 'Nos',
          unitRate: 12000,
          taxableAmount: 72000,
          gstAmount: 3600,
          totalAmount: 75600,
        ),
        // Individual site issue: AC Cable (+50) -> total cables 200
        VendorMaterialTransaction(
          id: 'vmt-2',
          assignmentId: 'asg-1',
          vendorId: 'vnd-a',
          customerId: 'cust-1',
          transactionType: 'ISSUE',
          entryKind: 'ISSUE',
          transactionDate: DateTime(2026, 11, 16),
          itemName: 'Solar AC Cable 4 sq.mm 3-Core',
          itemCategory: 'BOS',
          quantity: 50,
          unit: 'Mtrs',
          unitRate: 70,
          taxableAmount: 3500,
          gstAmount: 630,
          totalAmount: 4130,
        ),
        // Individual site issue: Lightning Arrester (+1) -> total other 4
        VendorMaterialTransaction(
          id: 'vmt-3',
          assignmentId: 'asg-1',
          vendorId: 'vnd-a',
          customerId: 'cust-1',
          transactionType: 'ISSUE',
          entryKind: 'ISSUE',
          transactionDate: DateTime(2026, 12, 19),
          itemName: 'Lightning Arrester Mast',
          itemCategory: 'OTHER',
          quantity: 1,
          unit: 'Set',
          unitRate: 2500,
          taxableAmount: 2500,
          gstAmount: 450,
          totalAmount: 2950,
        ),
        // Issue row linked via outwardId to out-1 (must NOT double count)
        VendorMaterialTransaction(
          id: 'vmt-dup-out',
          assignmentId: 'asg-1',
          vendorId: 'vnd-a',
          customerId: 'cust-1',
          transactionType: 'ISSUE',
          entryKind: 'ISSUE',
          outwardId: 'out-1',
          transactionDate: DateTime(2026, 10, 5),
          itemName: 'Solar PV Modules (550Wp TopCon Bifacial)',
          itemCategory: 'SOLAR_PANEL',
          quantity: 12,
          unit: 'Nos',
          unitRate: 11500,
          taxableAmount: 138000,
          gstAmount: 6900,
          totalAmount: 144900,
        ),
        // Receipt acknowledgement (tracking only, must NOT add or subtract)
        VendorMaterialTransaction(
          id: 'vmt-ack',
          assignmentId: 'asg-1',
          vendorId: 'vnd-a',
          customerId: 'cust-1',
          transactionType: 'RECEIPT',
          entryKind: 'RECEIPT_ACK',
          outwardId: 'out-1',
          transactionDate: DateTime(2026, 10, 6),
          itemName: 'Solar Inverter 5 kW 3-Phase',
          itemCategory: 'INVERTER',
          quantity: 2,
          unit: 'Nos',
          unitRate: 0,
          taxableAmount: 0,
          gstAmount: 0,
          totalAmount: 0,
        ),
        // Confirmed physical return: -2 Solar Panels -> net 16, -20m Cable -> net 180
        VendorMaterialTransaction(
          id: 'vmt-ret-1',
          assignmentId: 'asg-1',
          vendorId: 'vnd-a',
          customerId: 'cust-1',
          transactionType: 'RETURN',
          entryKind: 'PHYSICAL_RETURN',
          transactionDate: DateTime(2026, 12, 18),
          itemName: '550Wp Mono PERC Solar Panel',
          itemCategory: 'SOLAR_PANEL',
          quantity: 2,
          unit: 'Nos',
          unitRate: 12000,
          taxableAmount: 24000,
          gstAmount: 1200,
          totalAmount: 25200,
          status: 'Active',
        ),
        VendorMaterialTransaction(
          id: 'vmt-ret-2',
          assignmentId: 'asg-1',
          vendorId: 'vnd-a',
          customerId: 'cust-1',
          transactionType: 'RETURN',
          entryKind: 'PHYSICAL_RETURN',
          transactionDate: DateTime(2026, 12, 18),
          itemName: 'Solar DC Cable 4 sq.mm (Polycab)',
          itemCategory: 'BOS',
          quantity: 20,
          unit: 'Mtrs',
          unitRate: 42,
          taxableAmount: 840,
          gstAmount: 151.2,
          totalAmount: 991.2,
          status: 'Active',
        ),
        // Cancelled physical return (must NOT subtract)
        VendorMaterialTransaction(
          id: 'vmt-ret-cancelled',
          assignmentId: 'asg-1',
          vendorId: 'vnd-a',
          customerId: 'cust-1',
          transactionType: 'RETURN',
          entryKind: 'PHYSICAL_RETURN',
          transactionDate: DateTime(2026, 12, 19),
          itemName: 'Solar Inverter 5 kW 3-Phase',
          itemCategory: 'INVERTER',
          quantity: 1,
          unit: 'Nos',
          unitRate: 38000,
          taxableAmount: 38000,
          gstAmount: 1900,
          totalAmount: 39900,
          status: 'Cancelled',
        ),
        // Cancelled individual issue (must NOT add)
        VendorMaterialTransaction(
          id: 'vmt-iss-cancelled',
          assignmentId: 'asg-1',
          vendorId: 'vnd-a',
          customerId: 'cust-1',
          transactionType: 'ISSUE',
          entryKind: 'ISSUE',
          transactionDate: DateTime(2026, 12, 19),
          itemName: 'GI Mounting Structure',
          itemCategory: 'BOS',
          quantity: 9,
          unit: 'Sets',
          unitRate: 14000,
          taxableAmount: 126000,
          gstAmount: 22680,
          totalAmount: 148680,
          status: 'Cancelled',
        ),
        // Vendor B issue (must NOT leak to Vendor A)
        VendorMaterialTransaction(
          id: 'vmt-b1',
          assignmentId: 'asg-b1',
          vendorId: 'vnd-b',
          customerId: 'cust-b1',
          transactionType: 'ISSUE',
          entryKind: 'ISSUE',
          transactionDate: DateTime(2026, 12, 19),
          itemName: 'ACDB & DCDB Box',
          itemCategory: 'BOS',
          quantity: 8,
          unit: 'Sets',
          unitRate: 3000,
          taxableAmount: 24000,
          gstAmount: 4320,
          totalAmount: 28320,
        ),
      ];

      final countsA = SubVendorFinancialEngine.computeCumulativeMaterialQuantities(
        siteMaterials: siteMaterials,
        materialOutwards: bulkOutwards,
        vendorId: 'vnd-a',
        asOfDate: asOf,
      );

      expect(countsA.solarPanels, equals(16.0)); // 12 bulk + 6 indiv - 2 return
      expect(countsA.inverters, equals(2.0)); // 2 bulk (cancelled return & future excluded)
      expect(countsA.acdbDcdb, equals(2.0)); // 2 bulk
      expect(countsA.cables, equals(180.0)); // 150 bulk + 50 indiv - 20 return
      expect(countsA.giStructure, equals(2.0)); // 2 bulk (cancelled indiv excluded)
      expect(countsA.otherMaterials, equals(4.0)); // 3 bulk + 1 indiv
      expect(countsA.grossIssuedTotal, equals(228.0));
      expect(countsA.returnedTotal, equals(22.0));
      expect(countsA.netIssuedTotal, equals(206.0));

      final countsB = SubVendorFinancialEngine.computeCumulativeMaterialQuantities(
        siteMaterials: siteMaterials,
        materialOutwards: bulkOutwards,
        vendorId: 'vnd-b',
        asOfDate: asOf,
      );
      expect(countsB.solarPanels, equals(50.0));
      expect(countsB.acdbDcdb, equals(8.0));
      expect(countsB.inverters, equals(0.0));
    });

    test('Classifies real-world production spellings, typos, and brand names accurately', () {
      final prodOutwards = <SubVendorMaterialOutward>[
        SubVendorMaterialOutward(
          id: 'out-prod-1',
          outwardNumber: 'OUT-P1',
          vendorId: 'vnd-prod',
          vendorName: 'Dhanshree solar',
          outwardDate: DateTime(2026, 12, 10),
          status: 'Active',
          items: const [
            SubVendorMaterialOutwardItem(id: 'p1', outwardId: 'out-prod-1', materialName: 'waree 540w', quantity: 48),
            SubVendorMaterialOutwardItem(id: 'p2', outwardId: 'out-prod-1', materialName: 'waree 540w panel', quantity: 6),
            SubVendorMaterialOutwardItem(id: 'p3', outwardId: 'out-prod-1', materialName: 'waree 585w panel', quantity: 6),
            SubVendorMaterialOutwardItem(id: 'p4', outwardId: 'out-prod-1', materialName: 'polycab inveter 3.6kw', itemCode: 'MAT-OTH-018', quantity: 9),
            SubVendorMaterialOutwardItem(id: 'p5', outwardId: 'out-prod-1', materialName: 'acdc-l&t', quantity: 8),
            SubVendorMaterialOutwardItem(id: 'p6', outwardId: 'out-prod-1', materialName: 'ACDB', quantity: 1),
            SubVendorMaterialOutwardItem(id: 'p7', outwardId: 'out-prod-1', materialName: 'Solar DC Cable 4 sq.mm (Polycab)', quantity: 500),
            SubVendorMaterialOutwardItem(id: 'p8', outwardId: 'out-prod-1', materialName: 'ac wire 4sqmm polycab', quantity: 90),
            SubVendorMaterialOutwardItem(id: 'p9', outwardId: 'out-prod-1', materialName: '16sqmm wire', quantity: 4),
            SubVendorMaterialOutwardItem(id: 'p10', outwardId: 'out-prod-1', materialName: 'ss cable', quantity: 1),
            SubVendorMaterialOutwardItem(id: 'p11', outwardId: 'out-prod-1', materialName: 'appolo gi pipe', quantity: 618.01),
            SubVendorMaterialOutwardItem(id: 'p12', outwardId: 'out-prod-1', materialName: 'gp pipe', quantity: 913),
            SubVendorMaterialOutwardItem(id: 'p13', outwardId: 'out-prod-1', materialName: 'cable trey', quantity: 5),
            SubVendorMaterialOutwardItem(id: 'p14', outwardId: 'out-prod-1', materialName: 'flexbile 25mm', quantity: 300),
            SubVendorMaterialOutwardItem(id: 'p15', outwardId: 'out-prod-1', materialName: '20mm pipe', quantity: 115),
            SubVendorMaterialOutwardItem(id: 'p16', outwardId: 'out-prod-1', materialName: 'LA-kit', quantity: 5),
            SubVendorMaterialOutwardItem(id: 'p17', outwardId: 'out-prod-1', materialName: 'Chemical Earthing Kit (3 Electrodes + Compound)', quantity: 2),
          ],
        ),
      ];
      final prodSite = <VendorMaterialTransaction>[
        VendorMaterialTransaction(
          id: 'vmt-p1',
          assignmentId: 'asg-p1',
          vendorId: 'vnd-prod',
          customerId: 'c-p1',
          transactionType: 'ISSUE',
          entryKind: 'ISSUE',
          transactionDate: DateTime(2026, 12, 11),
          itemName: 'tata 3.5kw kit',
          itemCategory: 'SOLAR_PANEL',
          quantity: 1,
          unit: 'NOS',
          unitRate: 0,
          taxableAmount: 0,
          gstAmount: 0,
          totalAmount: 0,
        ),
      ];

      final counts = SubVendorFinancialEngine.computeCumulativeMaterialQuantities(
        siteMaterials: prodSite,
        materialOutwards: prodOutwards,
        vendorId: 'vnd-prod',
        asOfDate: DateTime(2026, 12, 20),
      );
      expect(counts.solarPanels, equals(66.0));
      expect(counts.inverters, equals(10.0));
      expect(counts.acdbDcdb, equals(9.0));
      expect(counts.cables, equals(595.0));
      expect(counts.giStructure, equals(1531.01));
      expect(counts.otherMaterials, equals(427.0));
    });
  });
}
