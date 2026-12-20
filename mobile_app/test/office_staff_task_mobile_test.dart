import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/models/office_task.dart';

void main() {
  group('Mobile Office Staff Tasks Test Suite', () {
    test('Task status transitions: Start, Hold, Complete', () {
      final initial = OfficeTask(
        id: 'task-mob-1',
        customerId: 'cust-1',
        customerName: 'Suresh Patil',
        consumerNo: '998877665544',
        village: 'Rahata',
        title: 'Document Collection - Suresh Patil',
        taskType: OfficeTaskType.documentCollection,
        priority: OfficeTaskPriority.high,
        status: OfficeTaskStatus.pending,
        assignedToName: 'Pooja',
      );

      expect(initial.status, OfficeTaskStatus.pending);
      expect(initial.isCompleted, isFalse);

      // 1. Staff starts task -> In Progress
      final startedTime = DateTime.now();
      final inProgress = initial.copyWith(
        status: OfficeTaskStatus.inProgress,
        startedAt: startedTime,
      );
      expect(inProgress.status, OfficeTaskStatus.inProgress);
      expect(inProgress.startedAt, startedTime);

      // 2. Staff puts on Hold
      final onHold = inProgress.copyWith(
        status: OfficeTaskStatus.hold,
        holdReason: 'Customer requested callback after 5 PM',
      );
      expect(onHold.status, OfficeTaskStatus.hold);
      expect(onHold.holdReason, contains('callback after 5 PM'));

      // 3. Staff Completes task
      final completedTime = DateTime.now();
      final completed = onHold.copyWith(
        status: OfficeTaskStatus.completed,
        completedAt: completedTime,
        completionNote: 'Received Aadhar & Electricity bill photos via WhatsApp',
      );
      expect(completed.status, OfficeTaskStatus.completed);
      expect(completed.isCompleted, isTrue);
      expect(completed.completionNote, isNotNull);
    });

    test('All 14 Task Types are defined and selectable', () {
      expect(OfficeTaskType.allTypes.length, 14);
      expect(OfficeTaskType.allTypes, contains('PM Surya Ghar Document'));
      expect(OfficeTaskType.allTypes, contains('Payment Follow-up'));
      expect(OfficeTaskType.allTypes, contains('Billing Issue'));
    });

    test('Local SQLite schema columns match OfficeTask map keys', () {
      final task = OfficeTask(
        id: 't-1',
        customerName: 'Anil Kumar',
        consumerNo: '112233445566',
        title: 'Agreement Follow-up',
        taskType: OfficeTaskType.agreement,
        assignedToName: 'Rahul',
      );

      final map = task.toMap();
      expect(map.containsKey('id'), isTrue);
      expect(map.containsKey('customer_id'), isTrue);
      expect(map.containsKey('customer_name'), isTrue);
      expect(map.containsKey('consumer_no'), isTrue);
      expect(map.containsKey('village'), isTrue);
      expect(map.containsKey('title'), isTrue);
      expect(map.containsKey('task_type'), isTrue);
      expect(map.containsKey('priority'), isTrue);
      expect(map.containsKey('status'), isTrue);
      expect(map.containsKey('assigned_to_name'), isTrue);
      expect(map.containsKey('source_module'), isTrue);
      expect(map.containsKey('is_auto_synced'), isTrue);

      final sqlMap = task.toSqliteMap();
      expect(sqlMap['is_auto_synced'], equals(0));
    });

    test('CentralTaskDashboardSummary counts Staff & Module stats accurately', () {
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      final tasks = [
        OfficeTask(
          id: 'c1',
          customerName: 'A',
          consumerNo: '1',
          title: 'PM Reg',
          taskType: OfficeTaskType.pmSuryaGhar,
          sourceModule: CentralTaskModule.pmSuryaGharRegistrationPending,
          status: OfficeTaskStatus.pending,
          dueDate: yesterday,
          assignedToName: 'Avinash more',
        ),
        OfficeTask(
          id: 'c2',
          customerName: 'B',
          consumerNo: '2',
          title: 'Docs',
          taskType: OfficeTaskType.documentCollection,
          sourceModule: CentralTaskModule.customerDocumentsPending,
          status: OfficeTaskStatus.inProgress,
          assignedToName: 'Avinash more',
        ),
        OfficeTask(
          id: 'c3',
          customerName: 'C',
          consumerNo: '3',
          title: 'Pay',
          taskType: OfficeTaskType.paymentFollowUp,
          sourceModule: CentralTaskModule.paymentPending,
          status: OfficeTaskStatus.completed,
          assignedToName: 'Admin',
        ),
      ];

      final summary = CentralTaskDashboardSummary.fromTasks(tasks);
      expect(summary.totalTasks, equals(3));
      expect(summary.openTasks, equals(2));
      expect(summary.pendingTasks, equals(1));
      expect(summary.inProgressTasks, equals(1));
      expect(summary.completedTasks, equals(1));
      expect(summary.overdueTasks, equals(1));
      expect(summary.moduleSummary.length, equals(3));
      expect(summary.staffSummary.first.staffName, equals('Avinash more'));
      expect(summary.staffSummary.first.openCount, equals(2));
    });
  });
}
