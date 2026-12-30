/// Type-ahead keyword completions from OpenAPI
/// `/openapi/music/basic/search/suggest/keyword/get/v2`.
class SearchSuggestions {
  const SearchSuggestions({this.keywords = const []});

  static const SearchSuggestions empty = SearchSuggestions();

  final List<String> keywords;

  bool get isEmpty => keywords.isEmpty;
}
