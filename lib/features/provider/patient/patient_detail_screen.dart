import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/auth_state.dart';
import '../../../core/api_client.dart';
import '../../../shared/async_error_view.dart';
import '../../../shared/i18n.dart';
import '../../../shared/risk_pill.dart';
import '../../patient/screening/models.dart';

final _patientProvider = FutureProvider.family<Map<String, dynamic>, int>((ref, patientId) async {
  ref.watch(sessionUserIdProvider);
  final res = await dio.get('/patients/$patientId');
  return {'patient': res.data['patient'], 'rank': res.data['rank']};
});

final patientHistoryProvider = FutureProvider.family<Map<String, dynamic>, int>((ref, patientId) async {
  ref.watch(sessionUserIdProvider);
  final res = await dio.get('/patients/$patientId/history');
  return {
    'symptomReports': res.data['symptomReports'] as List,
    'screeningAssessments': (res.data['screeningAssessments'] as List)
        .map((a) => ScreeningAssessment.fromJson(a as Map<String, dynamic>))
        .toList(),
  };
});

class PatientDetailScreen extends ConsumerWidget {
  final int patientId;
  const PatientDetailScreen({super.key, required this.patientId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final patientAsync = ref.watch(_patientProvider(patientId));
    final historyAsync = ref.watch(patientHistoryProvider(patientId));

    return Scaffold(
      appBar: AppBar(title: Text(AppStrings.t('patient'))),
      body: patientAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) =>
            AsyncErrorView(message: apiErrorMessage(e), onRetry: () => ref.invalidate(_patientProvider(patientId))),
        data: (data) {
          final patient = data['patient'] as Map<String, dynamic>;
          final code = 'P${(data['rank'] as int).toString().padLeft(4, '0')}';
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(_patientProvider(patientId));
              ref.invalidate(patientHistoryProvider(patientId));
            },
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text('${patient['name']} · $code', style: Theme.of(context).textTheme.titleLarge),
                if (patient['phone'] != null) Text(patient['phone'] as String),
                if (patient['email'] != null) Text(patient['email'] as String),
                const SizedBox(height: 24),
                Text(AppStrings.t('screeningHistory'), style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                historyAsync.when(
                  loading: () => const Center(child: CircularProgressIndicator()),
                  error: (e, _) => AsyncErrorView(
                    message: apiErrorMessage(e),
                    onRetry: () => ref.invalidate(patientHistoryProvider(patientId)),
                  ),
                  data: (history) {
                    final assessments = history['screeningAssessments'] as List<ScreeningAssessment>;
                    if (assessments.isEmpty) return Text(AppStrings.t('noScreeningsYet'));
                    return Column(
                      children: assessments.map((a) {
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: RiskPill(risk: a.overallRisk),
                          subtitle: Text(a.createdAt.toLocal().toString()),
                          trailing: a.redFlag
                              ? Text(AppStrings.t('redFlag'),
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelSmall!
                                      .copyWith(color: Theme.of(context).colorScheme.error))
                              : null,
                        );
                      }).toList(),
                    );
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
