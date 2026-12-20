import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/auth/session_controller.dart';
import '../../core/format.dart';
import '../../core/strings.dart';
import '../../core/ui_errors.dart';
import '../../data/api/api_exception.dart';
import '../../data/api/client_api.dart';
import '../../data/local/draft_store.dart';
import '../../data/models/search_query.dart';
import '../../data/models/trip_result.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/empty_state.dart';
import '../booking/boarding_form_page.dart';
import '../booking/booking_flow_controller.dart';
import 'bus_result_card.dart';

/// Search results list. In [selectOnly] mode tapping a card pops the
/// [TripResult] to the caller (used by round trip / rebook pickers).
class SearchResultsPage extends StatefulWidget {
  const SearchResultsPage({
    super.key,
    required this.query,
    this.selectOnly = false,
  });

  final SearchQuery query;
  final bool selectOnly;

  @override
  State<SearchResultsPage> createState() => _SearchResultsPageState();
}

class _SearchResultsPageState extends State<SearchResultsPage> {
  late SearchQuery _query;
  List<TripResult> _results = const [];
  bool _loading = true;
  String? _error;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _query = widget.query;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await context.read<ClientApi>().search(_query);
      if (!mounted) return;
      setState(() {
        _results = response.results;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        final fieldMsg = e.errors?.values
            .expand((e) => e)
            .where((m) => m.trim().isNotEmpty)
            .join('\n');
        _error = (fieldMsg != null && fieldMsg.isNotEmpty)
            ? fieldMsg
            : formatUiError(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = formatUiError(e);
      });
    }
  }

  Future<void> _tryNextDay() async {
    final parsed = DateTime.tryParse(_query.departureDate);
    if (parsed == null) return;
    final next = parsed.add(const Duration(days: 1));
    final date = '${next.year.toString().padLeft(4, '0')}-'
        '${next.month.toString().padLeft(2, '0')}-'
        '${next.day.toString().padLeft(2, '0')}';
    setState(() => _query = _query.copyWith(departureDate: date));
    await _load();
  }

  void _openTrip(TripResult trip) {
    if (widget.selectOnly) {
      Navigator.of(context).pop(trip);
      return;
    }
    if (_started) return;
    _started = true;
    final flow = BookingFlowController(
      api: context.read<ClientApi>(),
      draftStore: context.read<DraftStore>(),
      session: context.read<SessionController>(),
    );
    flow.startSearch(_query);
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => BoardingFormPage(flow: flow, trip: trip),
          ),
        )
        .whenComplete(() => _started = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.selectOnly ? 'Select trip' : 'Search results'),
      ),
      body: AppGradientBackground(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_query.from.name} → ${_query.to.name}',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${AppFormat.date(_query.departureDate)} · '
                    '${_query.passengers} passenger(s)'
                    '${_query.busClass != 'any' ? ' · Class ${_query.busClass}' : ''}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: _buildBody(theme)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return EmptyState(
        icon: Icons.cloud_off_rounded,
        title: 'Could not search buses',
        message: _error,
        actionLabel: AppStrings.retry,
        onAction: _load,
      );
    }
    if (_results.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          children: [
            const SizedBox(height: 60),
            EmptyState(
              icon: Icons.directions_bus_outlined,
              title: AppStrings.noBusesFound,
              message: 'Try another date or route.',
              actionLabel: AppStrings.tryNextDay,
              onAction: _tryNextDay,
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        itemCount: _results.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, i) {
          final trip = _results[i];
          return BusResultCard(trip: trip, onTap: () => _openTrip(trip));
        },
      ),
    );
  }
}
