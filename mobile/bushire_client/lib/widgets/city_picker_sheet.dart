import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/settings_controller.dart';
import '../data/models/city.dart';

/// Searchable bottom sheet for picking a city from `/api/client/cities`.
Future<City?> showCityPicker(
  BuildContext context, {
  String title = 'Select city',
}) {
  return showModalBottomSheet<City>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _CityPickerSheet(title: title),
  );
}

class _CityPickerSheet extends StatefulWidget {
  const _CityPickerSheet({required this.title});

  final String title;

  @override
  State<_CityPickerSheet> createState() => _CityPickerSheetState();
}

class _CityPickerSheetState extends State<_CityPickerSheet> {
  final _search = TextEditingController();
  List<City> _all = const [];
  List<City> _filtered = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final settings = context.read<SettingsController>();
      final cities = await settings.loadCities(force: _all.isEmpty);
      if (!mounted) return;
      setState(() {
        _all = cities;
        _filtered = cities;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _onQueryChanged(String value) async {
    final q = value.trim().toLowerCase();
    if (q.isEmpty) {
      setState(() => _filtered = _all);
      return;
    }
    setState(() {
      _filtered = _all
          .where((c) => c.name.toLowerCase().contains(q))
          .toList(growable: false);
    });
    // Optional server-side search when local list has no matches.
    if (_filtered.isEmpty) {
      try {
        final remote = await context.read<SettingsController>().searchCities(value);
        if (!mounted) return;
        setState(() => _filtered = remote);
      } catch (_) {
        // Local filtering remains.
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        minChildSize: 0.4,
        builder: (context, controller) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(widget.title, style: theme.textTheme.titleLarge),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _search,
                autofocus: true,
                onChanged: _onQueryChanged,
                decoration: const InputDecoration(
                  hintText: 'Search city',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(_error!, textAlign: TextAlign.center),
                                const SizedBox(height: 10),
                                FilledButton(
                                  onPressed: _load,
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : _filtered.isEmpty
                          ? Center(
                              child: Text(
                                'No cities found',
                                style: theme.textTheme.bodyMedium,
                              ),
                            )
                          : ListView.separated(
                              controller: controller,
                              padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
                              itemCount: _filtered.length,
                              separatorBuilder: (_, _) => const Divider(height: 1),
                              itemBuilder: (context, i) {
                                final city = _filtered[i];
                                return ListTile(
                                  leading: const Icon(Icons.location_city_outlined),
                                  title: Text(city.name),
                                  onTap: () => Navigator.of(context).pop(city),
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
    );
  }
}
