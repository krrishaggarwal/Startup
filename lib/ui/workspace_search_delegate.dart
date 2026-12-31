import 'package:flutter/material.dart';

import '../core/workspace_search.dart';

class WorkspaceSearchDelegate extends SearchDelegate<WorkspaceSearchResult?> {
  WorkspaceSearchDelegate({required this.search})
    : super(searchFieldLabel: 'Search products, people and documents');
  final List<WorkspaceSearchResult> Function(String) search;

  @override
  List<Widget> buildActions(BuildContext context) => [
    IconButton(
      tooltip: 'Clear search',
      onPressed: () {
        query = '';
      },
      icon: const Icon(Icons.clear),
    ),
  ];
  @override
  Widget buildLeading(BuildContext context) => IconButton(
    tooltip: 'Close search',
    onPressed: () => close(context, null),
    icon: const Icon(Icons.arrow_back),
  );
  Widget _results(BuildContext context) {
    if (query.trim().isEmpty) {
      return const Center(
        child: Text('Enter a product, person or document number.'),
      );
    }
    final results = search(query);
    if (results.isEmpty) {
      return const Center(
        child: Text('No matches. Try another name or document number.'),
      );
    }
    return ListView(
      children: [
        for (final result in results)
          ListTile(
            title: Text(result.title),
            subtitle: Text(result.subtitle),
            onTap: () => close(context, result),
          ),
      ],
    );
  }

  @override
  Widget buildResults(BuildContext context) => _results(context);
  @override
  Widget buildSuggestions(BuildContext context) => _results(context);
}
